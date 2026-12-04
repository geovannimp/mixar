//! Shared library types.

use std::path::PathBuf;

use analyzer_core::AnalysisDurationMode;
use serde::{Deserialize, Serialize};

use crate::source::AudioSource;

/// Stable track identifier within a library.
#[derive(Clone, Debug, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub struct TrackId(pub String);

impl TrackId {
    /// Create a new track id.
    pub fn new(id: impl Into<String>) -> Self {
        Self(id.into())
    }

    /// Borrow the id as a string.
    pub fn as_str(&self) -> &str {
        &self.0
    }
}

impl From<String> for TrackId {
    fn from(id: String) -> Self {
        Self(id)
    }
}

impl From<&str> for TrackId {
    fn from(id: &str) -> Self {
        Self(id.to_string())
    }
}

impl std::fmt::Display for TrackId {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        self.0.fmt(f)
    }
}

/// Stable collection identifier within a library.
#[derive(Clone, Debug, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub struct CollectionId(pub String);

impl CollectionId {
    /// Create a new collection id.
    pub fn new(id: impl Into<String>) -> Self {
        Self(id.into())
    }

    /// Borrow the id as a string.
    pub fn as_str(&self) -> &str {
        &self.0
    }
}

impl From<String> for CollectionId {
    fn from(id: String) -> Self {
        Self(id)
    }
}

impl From<&str> for CollectionId {
    fn from(id: &str) -> Self {
        Self(id.to_string())
    }
}

impl std::fmt::Display for CollectionId {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        self.0.fmt(f)
    }
}

/// Stable playlist membership row id (`collection_entries.id`).
#[derive(Clone, Debug, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub struct CollectionEntryId(pub String);

impl CollectionEntryId {
    /// Create a new collection entry id.
    pub fn new(id: impl Into<String>) -> Self {
        Self(id.into())
    }

    /// Borrow the id as a string.
    pub fn as_str(&self) -> &str {
        &self.0
    }
}

impl From<String> for CollectionEntryId {
    fn from(id: String) -> Self {
        Self(id)
    }
}

impl From<&str> for CollectionEntryId {
    fn from(id: &str) -> Self {
        Self(id.to_string())
    }
}

impl std::fmt::Display for CollectionEntryId {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        self.0.fmt(f)
    }
}

/// The eight colour labels Rekordbox, Serato and Mixxx share.
///
/// A closed set rather than free-form `#RRGGBB`: device databases store a
/// colour *id* into their own fixed table, so an arbitrary hue could not be
/// written without silently snapping it anyway. The names are the ones the
/// CDJ database's `colors` table uses.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum ColorLabel {
    /// Pink.
    Pink,
    /// Red.
    Red,
    /// Orange.
    Orange,
    /// Yellow.
    Yellow,
    /// Green.
    Green,
    /// Aqua.
    Aqua,
    /// Blue.
    Blue,
    /// Purple.
    Purple,
}

impl ColorLabel {
    /// Every label, in device-table order.
    pub const ALL: [Self; 8] = [
        Self::Pink,
        Self::Red,
        Self::Orange,
        Self::Yellow,
        Self::Green,
        Self::Aqua,
        Self::Blue,
        Self::Purple,
    ];

    /// Canonical lowercase name (`"pink"`), used in storage and APIs.
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Pink => "pink",
            Self::Red => "red",
            Self::Orange => "orange",
            Self::Yellow => "yellow",
            Self::Green => "green",
            Self::Aqua => "aqua",
            Self::Blue => "blue",
            Self::Purple => "purple",
        }
    }

    /// Capitalized display name (`"Pink"`), used for tags and the UI.
    pub fn label(self) -> &'static str {
        match self {
            Self::Pink => "Pink",
            Self::Red => "Red",
            Self::Orange => "Orange",
            Self::Yellow => "Yellow",
            Self::Green => "Green",
            Self::Aqua => "Aqua",
            Self::Blue => "Blue",
            Self::Purple => "Purple",
        }
    }

    /// One-based id in the CDJ/XDJ `colors` table (pink = 1 … purple = 8).
    pub fn device_id(self) -> u8 {
        match self {
            Self::Pink => 1,
            Self::Red => 2,
            Self::Orange => 3,
            Self::Yellow => 4,
            Self::Green => 5,
            Self::Aqua => 6,
            Self::Blue => 7,
            Self::Purple => 8,
        }
    }

    /// Exact `0xRRGGBB` swatch this label is displayed with.
    ///
    /// These are the same eight values the Flutter UI paints
    /// (`color_labels.dart::colorLabelColor`), so a stored raw RGB that matches
    /// a label is indistinguishable from that label.
    pub fn rgb(self) -> u32 {
        match self {
            Self::Pink => 0xFF_0080,
            Self::Red => 0xFF_0000,
            Self::Orange => 0xFF_8000,
            Self::Yellow => 0xFF_FF00,
            Self::Green => 0x00_FF00,
            Self::Aqua => 0x00_FFFF,
            Self::Blue => 0x00_00FF,
            Self::Purple => 0x80_00FF,
        }
    }

    /// The label whose swatch is exactly `rgb`, if any.
    ///
    /// Exact equality only: arbitrary colours (a Serato white, a custom hue)
    /// keep their raw RGB and project to no label rather than the nearest one.
    pub fn from_rgb(rgb: u32) -> Option<Self> {
        Self::ALL.into_iter().find(|label| label.rgb() == rgb)
    }
}

impl std::str::FromStr for ColorLabel {
    /// Unknown labels are not an error value callers act on; `Err` is the unit
    /// type so `.parse().ok()` reads as "not one of ours".
    type Err = ();

    fn from_str(raw: &str) -> Result<Self, Self::Err> {
        match raw.trim().to_ascii_lowercase().as_str() {
            "pink" => Ok(Self::Pink),
            "red" => Ok(Self::Red),
            "orange" => Ok(Self::Orange),
            "yellow" => Ok(Self::Yellow),
            "green" => Ok(Self::Green),
            "aqua" => Ok(Self::Aqua),
            "blue" => Ok(Self::Blue),
            "purple" => Ok(Self::Purple),
            _ => Err(()),
        }
    }
}

impl std::fmt::Display for ColorLabel {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.write_str(self.label())
    }
}

/// File-tag and basic audio metadata for a track.
#[derive(Clone, Debug, Default, PartialEq, Serialize, Deserialize)]
pub struct TrackMetadata {
    /// Track title.
    pub title: Option<String>,
    /// Primary artist.
    pub artist: Option<String>,
    /// Album name.
    pub album: Option<String>,
    /// Genre.
    pub genre: Option<String>,
    /// Beats per minute.
    pub bpm: Option<f64>,
    /// Musical key (e.g. `"Am"`, `"F#m"`, `"Bb"`). Always musical notation — never Camelot / Open Key codes.
    pub key: Option<String>,
    /// Duration in milliseconds.
    pub duration_ms: Option<i32>,
    /// Sample rate in Hz.
    pub sample_rate: Option<u32>,
    /// Channel count.
    pub channels: Option<u16>,
    /// Bitrate in kbps, when known.
    pub bitrate_kbps: Option<u32>,
    /// ReplayGain track gain from tags (dB), when present (`REPLAYGAIN_TRACK_GAIN`).
    pub replaygain_track_gain_db: Option<f64>,
    /// International Standard Recording Code, when present in file tags.
    pub isrc: Option<String>,
    /// Star rating 1–5; `None` means unrated.
    pub rating: Option<u8>,
    /// Track energy level, 1–10, when known.
    pub energy: Option<u8>,
    /// Serato play count read from the file tags at import time.
    ///
    /// This is a baseline captured once on the insert path, not the effective
    /// play count: refreshes, rescans and edits never move it. `0` means the
    /// file carried no readable count.
    #[serde(default)]
    pub serato_play_count_baseline: i64,
    /// Free-form comment.
    pub comment: Option<String>,
    /// Release year.
    pub year: Option<u16>,
    /// Track number within its disc.
    pub track_number: Option<u16>,
    /// Disc number within its release.
    pub disc_number: Option<u16>,
    /// Colour label, when one of the eight device colors is assigned.
    pub color_label: Option<ColorLabel>,
    /// Exact 24-bit `0xRRGGBB` track colour, independent of [`Self::color_label`].
    ///
    /// Imported files can carry arbitrary vendor colours that no device palette
    /// contains. Storing them verbatim keeps the colour intact; `color_label` is
    /// the optional exact-match projection consumers still read. `Some(0)`
    /// (black) and `Some(0xFFFFFF)` (white) are real values, not absence.
    #[serde(default)]
    pub color_rgb: Option<u32>,
    /// Measured / effective loudness (LUFS) for normalization when known (e.g. analysis).
    pub loudness_lufs: Option<f64>,
}

impl TrackMetadata {
    /// Whether a bulk analyze pass should include this track.
    ///
    /// The non-force rule for collection-wide analysis: skip a track that already
    /// carries BPM or a key (from file tags or an earlier run) and one that has an
    /// analysis row, so re-running a batch is cheap and never overwrites curated
    /// tags. `already_analyzed` is the `track_analysis` row presence for this
    /// track — BPM/key alone cannot tell an analyzed track from a tagged one.
    ///
    /// Force analysis ignores all of this (the bulk dialog's force option).
    pub fn needs_analysis(&self, already_analyzed: bool) -> bool {
        if already_analyzed {
            return false;
        }
        // Trimmed like `needs_playback_analysis`: a blank key tag is not a key.
        self.bpm.is_none()
            && !self
                .key
                .as_deref()
                .is_some_and(|key| !key.trim().is_empty())
    }

    /// Whether [`Self::color_rgb`] is a 24-bit `0xRRGGBB` value.
    ///
    /// Writers reject out-of-range values instead of truncating them, so a
    /// malformed byte cannot silently turn into a different colour.
    pub fn has_valid_color_rgb(&self) -> bool {
        self.color_rgb.is_none_or(|rgb| rgb <= 0x00FF_FFFF)
    }
}

/// Kind of collection in the library.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum CollectionType {
    /// Real disk directory (`fs_path` required).
    Folder,
    /// User-defined track list (`sortable` controls order).
    Playlist,
}

impl CollectionType {
    /// Wire format used in storage (`folder` / `playlist`).
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Folder => "folder",
            Self::Playlist => "playlist",
        }
    }
}

impl std::str::FromStr for CollectionType {
    type Err = ();

    fn from_str(s: &str) -> std::result::Result<Self, Self::Err> {
        match s {
            "folder" => Ok(Self::Folder),
            "playlist" => Ok(Self::Playlist),
            _ => Err(()),
        }
    }
}

/// Type-specific collection settings.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(tag = "kind", rename_all = "snake_case")]
pub enum CollectionConfig {
    /// Real disk directory.
    Folder {
        /// Absolute path to a real directory on disk.
        fs_path: PathBuf,
        /// When true, folder scans recurse into subdirectories.
        #[serde(default = "default_scan_folder_tree")]
        scan_folder_tree: bool,
    },
    /// User-defined track list.
    Playlist {
        /// Ordered vs set (crate-like).
        sortable: bool,
    },
}

fn default_scan_folder_tree() -> bool {
    true
}

impl CollectionConfig {
    /// Folder or playlist.
    pub fn collection_type(&self) -> CollectionType {
        match self {
            Self::Folder { .. } => CollectionType::Folder,
            Self::Playlist { .. } => CollectionType::Playlist,
        }
    }
}

/// A collection: either a disk folder or a playlist.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct Collection {
    /// Library-stable identifier.
    pub id: CollectionId,
    /// Display name.
    pub name: String,
    /// Folder or playlist configuration.
    pub config: CollectionConfig,
}

impl Collection {
    /// Folder or playlist.
    pub fn collection_type(&self) -> CollectionType {
        self.config.collection_type()
    }

    /// Folder only: absolute path on disk.
    pub fn fs_path(&self) -> Option<&std::path::Path> {
        match &self.config {
            CollectionConfig::Folder { fs_path, .. } => Some(fs_path),
            CollectionConfig::Playlist { .. } => None,
        }
    }

    /// Playlist only: whether track order is meaningful.
    pub fn sortable(&self) -> bool {
        match &self.config {
            CollectionConfig::Folder { .. } => false,
            CollectionConfig::Playlist { sortable } => *sortable,
        }
    }
}

/// One track occurrence in a playlist collection.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct CollectionEntry {
    /// Stable membership row id.
    pub id: CollectionEntryId,
    /// Playlist collection id.
    pub collection_id: CollectionId,
    /// Track id.
    pub track_id: TrackId,
    /// Set when the playlist is `sortable`; `None` otherwise.
    pub position: Option<i32>,
}

/// Whether app-managed DJ metadata is mirrored into file tags.
///
/// `library.db` stays authoritative either way; write-back only makes the same
/// values visible to other software. See `codec::write_track_tags` for the
/// per-format fields and their lossiness.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum TagWriteBack {
    /// Never modify files (default).
    #[default]
    Off,
    /// Write BPM/key into the file's tags after analysis and manual beat-grid edits.
    On,
}

impl TagWriteBack {
    /// Whether write-back is enabled.
    pub fn is_on(self) -> bool {
        self == Self::On
    }
}

/// Library manager configuration.
#[derive(Clone, Debug, Default, PartialEq, Serialize, Deserialize)]
pub struct LibraryConfig {
    /// Optional write-back of app-managed DJ fields into file tags.
    #[serde(default)]
    pub tag_write_back: TagWriteBack,
}

/// Parameters for creating a collection (folder or playlist).
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct NewCollection {
    /// Display name. When `None` for a folder, derived from `fs_path`.
    pub name: Option<String>,
    /// Folder or playlist configuration.
    pub config: CollectionConfig,
}

impl NewCollection {
    /// Create a disk-folder collection (recurses into subfolders).
    pub fn folder(path: impl AsRef<std::path::Path>) -> Self {
        Self::folder_scan(path, true)
    }

    /// Create a disk-folder collection with an explicit recurse flag.
    pub fn folder_scan(path: impl AsRef<std::path::Path>, scan_folder_tree: bool) -> Self {
        Self {
            name: None,
            config: CollectionConfig::Folder {
                fs_path: path.as_ref().to_path_buf(),
                scan_folder_tree,
            },
        }
    }

    /// Create a disk-folder collection with an explicit display name.
    pub fn folder_named(path: impl AsRef<std::path::Path>, name: impl Into<String>) -> Self {
        Self {
            name: Some(name.into()),
            config: CollectionConfig::Folder {
                fs_path: path.as_ref().to_path_buf(),
                scan_folder_tree: true,
            },
        }
    }

    /// Create a playlist collection.
    pub fn playlist(name: impl Into<String>, sortable: bool) -> Self {
        Self {
            name: Some(name.into()),
            config: CollectionConfig::Playlist { sortable },
        }
    }
}

/// Partial update for collection configuration.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(tag = "kind", rename_all = "snake_case")]
pub enum CollectionConfigUpdate {
    /// Playlist only: ordered vs set.
    Playlist { sortable: bool },
}

/// Partial update for an existing collection.
#[derive(Clone, Debug, Default, PartialEq, Serialize, Deserialize)]
pub struct UpdateCollection {
    /// New display name.
    pub name: Option<String>,
    /// Type-specific settings to change.
    pub config: Option<CollectionConfigUpdate>,
}

impl UpdateCollection {
    /// Update the display name.
    pub fn name(name: impl Into<String>) -> Self {
        Self {
            name: Some(name.into()),
            config: None,
        }
    }

    /// Update whether a playlist is ordered.
    pub fn sortable(sortable: bool) -> Self {
        Self {
            name: None,
            config: Some(CollectionConfigUpdate::Playlist { sortable }),
        }
    }
}

/// Where a track's main cue came from.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum CueSource {
    /// Set on the deck with the CUE button.
    Manual,
    /// Read from another DJ application's library.
    Import,
    /// Detected by offline analysis (first audible frame).
    Analysis,
}

impl CueSource {
    /// Stable DB token.
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Manual => "manual",
            Self::Import => "import",
            Self::Analysis => "analysis",
        }
    }

    /// Parse a stored token; unknown values read as `Manual`.
    ///
    /// `Manual` is the sticky source, so a corrupt or future token can never be
    /// overwritten by the next analysis run.
    pub fn parse_token(value: &str) -> Self {
        match value {
            "analysis" => Self::Analysis,
            "import" => Self::Import,
            _ => Self::Manual,
        }
    }
}

/// Persisted main cue of a track.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct TrackCue {
    pub position_ms: i32,
    pub source: CueSource,
}

/// Options for [`WritableLibrary::analyze_track`].
///
/// Analysis only — stem generation is a separate action, so nothing here
/// configures it.
#[derive(Clone, Debug, Default, PartialEq, Serialize, Deserialize)]
pub struct AnalyzeTrackOptions {
    /// When true, DSP analysis replaces tag BPM/key and any stored beat grid.
    /// When false, existing tag values and stored beat grids are kept; analysis
    /// fills missing BPM/key fields and generates a grid only when none is stored.
    pub force: bool,
    /// How much of the track to analyze.
    pub analysis_duration: AnalysisDurationMode,
    /// Silence threshold (dBFS) for cue detection; `None` = analyzer default (−60).
    pub cue_threshold_db: Option<f32>,
}

impl AnalyzeTrackOptions {
    /// Prefer DSP analysis over file tags and any stored beat grid.
    pub fn force() -> Self {
        Self {
            force: true,
            analysis_duration: AnalysisDurationMode::Complete,
            cue_threshold_db: None,
        }
    }
}

/// Summary of a sync/scan operation.
#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct ScanReport {
    /// Newly imported tracks.
    pub added: usize,
    /// Existing tracks whose metadata was refreshed.
    pub updated: usize,
    /// Paths skipped (unsupported or unchanged policy).
    pub skipped: usize,
    /// Paths that failed to import.
    pub failed: usize,
    /// Per-path failure messages.
    pub errors: Vec<String>,
}

/// Options controlling a [`crate::Migratable`] import into a target library.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct MigrateOptions {
    /// Import watched directories as `Folder` collections.
    pub include_folders: bool,
    /// Import playlists as sortable `Playlist` collections.
    pub include_playlists: bool,
    /// Import crates as unsortable `Playlist` collections.
    pub include_crates: bool,
    /// Skip source lists whose `(name, sortable)` already exists in the target.
    /// Makes re-running an import idempotent instead of duplicating lists.
    pub skip_existing_lists: bool,
    /// Copy hot cues and saved loops for every imported track (Rekordbox).
    /// Upserts per slot, so a re-import refreshes rather than duplicates.
    pub include_cues: bool,
}

impl Default for MigrateOptions {
    fn default() -> Self {
        Self {
            include_folders: true,
            include_playlists: true,
            include_crates: true,
            skip_existing_lists: true,
            include_cues: true,
        }
    }
}

/// Result of importing an external library into a target.
#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct MigrateReport {
    /// Tracks newly inserted into the target pool.
    pub tracks_added: usize,
    /// Tracks already present in the target pool and refreshed.
    pub tracks_updated: usize,
    /// Imported tracks whose file was absent on disk (counted, still imported).
    pub tracks_missing_files: usize,
    /// `Folder` collections created.
    pub folders_imported: usize,
    /// Sortable `Playlist` collections created.
    pub playlists_imported: usize,
    /// Unsortable (crate) `Playlist` collections created.
    pub crates_imported: usize,
    /// Collections skipped because an equivalent one already existed
    /// (a folder at the same path, or a list with the same name and kind).
    pub collections_skipped: usize,
    /// Items that failed to import.
    pub failed: usize,
    /// Hot cues copied into the target (Rekordbox only).
    pub hot_cues_imported: usize,
    /// Saved loops copied into the target (Rekordbox only).
    pub loops_imported: usize,
    /// Per-item failure messages.
    pub errors: Vec<String>,
}

/// A hot cue copied into the target library.
///
/// Imported from an external library (Rekordbox, …) rather than played in: the
/// canonical store keeps these in `track_hot_cue` and the deck reads them back
/// through the same code path as a cue the user set.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct HotCueImport {
    /// Hot-cue slot, 0-based (`0` is Rekordbox's cue A). Store accepts 0–15.
    pub slot: u8,
    /// Cue position in milliseconds. Non-negative; the canonical store keeps
    /// milliseconds as `i32` (over 24 days of audio), so importers clamp or
    /// drop rows outside that range.
    pub position_ms: i32,
    /// Loop length when the cue is a hot loop.
    pub loop_length_beats: Option<i32>,
    /// Colour as `#RRGGBB`; the store keeps it verbatim.
    pub color: Option<String>,
    /// DJ-assigned label.
    pub label: Option<String>,
}

/// A saved loop copied into the target library (`track_loop`).
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct LoopImport {
    /// Loop slot, 0-based. Store accepts 0–15.
    pub slot: u8,
    /// Loop start in milliseconds, non-negative.
    pub in_ms: i32,
    /// Loop end in milliseconds; must be after [`LoopImport::in_ms`].
    ///
    /// Both bounds are `i32` because that is the store's column width (over 24
    /// days of audio); importers clamp or drop rows outside it.
    pub out_ms: i32,
    /// DJ-assigned label.
    pub label: Option<String>,
    /// Colour as `#RRGGBB`.
    pub color: Option<String>,
}

/// Outcome of [`crate::WritableLibrary::import_track`].
///
/// `source` is the pool entry for the imported path; its file may be absent on
/// disk (see [`crate::WritableLibrary::import_track`]), in which case it is
/// listed but not playable. Callers must not assume the file exists.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct ImportedTrack {
    /// The upserted library source.
    pub source: AudioSource,
    /// True when the track was newly inserted; false when an existing row was updated.
    pub created: bool,
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn color_label_round_trips_and_maps_device_ids() {
        for (index, label) in ColorLabel::ALL.iter().enumerate() {
            assert_eq!(label.device_id() as usize, index + 1);
            assert_eq!(label.to_string().parse(), Ok(*label));
            assert_eq!(label.label().to_ascii_lowercase().parse(), Ok(*label));
        }
        assert_eq!("  PINK ".parse(), Ok(ColorLabel::Pink));
        assert_eq!("mauve".parse::<ColorLabel>(), Err(()));
    }

    #[test]
    fn color_label_rgb_swatches_match_the_ui_exactly() {
        let expected = [
            (ColorLabel::Pink, 0xFF_0080),
            (ColorLabel::Red, 0xFF_0000),
            (ColorLabel::Orange, 0xFF_8000),
            (ColorLabel::Yellow, 0xFF_FF00),
            (ColorLabel::Green, 0x00_FF00),
            (ColorLabel::Aqua, 0x00_FFFF),
            (ColorLabel::Blue, 0x00_00FF),
            (ColorLabel::Purple, 0x80_00FF),
        ];
        assert_eq!(ColorLabel::ALL.len(), expected.len());
        for (label, rgb) in expected {
            assert_eq!(label.rgb(), rgb);
            assert_eq!(ColorLabel::from_rgb(rgb), Some(label));
        }
        // Arbitrary colours never snap to the nearest swatch.
        assert_eq!(ColorLabel::from_rgb(0x99_FF99), None);
        assert_eq!(ColorLabel::from_rgb(0x00_0000), None);
        assert_eq!(ColorLabel::from_rgb(0xFF_FFFF), None);
    }

    #[test]
    fn raw_colour_accepts_only_24_bit_values() {
        assert!(TrackMetadata::default().has_valid_color_rgb());
        assert!(TrackMetadata {
            color_rgb: Some(0),
            ..TrackMetadata::default()
        }
        .has_valid_color_rgb());
        assert!(TrackMetadata {
            color_rgb: Some(0x00FF_FFFF),
            ..TrackMetadata::default()
        }
        .has_valid_color_rgb());
        assert!(!TrackMetadata {
            color_rgb: Some(0x0100_0000),
            ..TrackMetadata::default()
        }
        .has_valid_color_rgb());
        assert!(!TrackMetadata {
            color_rgb: Some(u32::MAX),
            ..TrackMetadata::default()
        }
        .has_valid_color_rgb());
    }

    #[test]
    fn cue_source_tokens_round_trip_and_unknown_reads_manual() {
        for source in [CueSource::Manual, CueSource::Import, CueSource::Analysis] {
            assert_eq!(CueSource::parse_token(source.as_str()), source);
        }
        // A corrupt or future token must never read as analysis-owned, or the
        // next analysis run would overwrite a cue it does not own.
        assert_eq!(CueSource::parse_token("bogus"), CueSource::Manual);
        assert_eq!(CueSource::parse_token(""), CueSource::Manual);
    }

    #[test]
    fn needs_analysis_truth_table() {
        // Empty metadata needs analysis.
        assert!(TrackMetadata::default().needs_analysis(false));
        // Already-analyzed tracks are skipped even with empty tags.
        assert!(!TrackMetadata::default().needs_analysis(true));
        // Tag BPM or key skips the track.
        assert!(!TrackMetadata {
            bpm: Some(128.0),
            ..TrackMetadata::default()
        }
        .needs_analysis(false));
        assert!(!TrackMetadata {
            key: Some("Am".into()),
            ..TrackMetadata::default()
        }
        .needs_analysis(false));
        // A blank key tag is not a key.
        assert!(TrackMetadata {
            key: Some("   ".into()),
            ..TrackMetadata::default()
        }
        .needs_analysis(false));
    }
}
