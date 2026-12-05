//! Track-information write-back into file tags (lofty).
//!
//! Mixar keeps track information authoritative in `library.db`; this module
//! mirrors it into the file's own tags so other software sees the same values.
//! It is the only place Mixar mutates a music file, so it is:
//!
//! - **opt-in** (`LibraryConfig::tag_write_back`),
//! - **field-scoped**: only the fields the caller passes are touched; anything
//!   else in the file (pictures, ReplayGain, foreign keys) is left exactly as it
//!   was. Serato frames are untouched unless the caller passes a
//!   [`SeratoWriteSnapshot`] *and* the file already carries the matching
//!   descriptor — see [`write_track_payload`],
//! - **idempotent**: fields already carrying the wanted value are left alone, and
//!   a file with nothing to change is never rewritten,
//! - **atomic**: a change is written to a verified copy beside the original and
//!   only then renamed over it, so every failure leaves the file byte-identical.
//!
//! Field per container (lofty/TagLib mapping, matching MusicBrainz Picard):
//!
//! |           | ID3v2 (mp3/wav/aiff/aac) | Vorbis comments (flac/ogg/opus) | MP4 `ilst` (m4a)                    | APE (ape/wv/mpc) |
//! |-----------|--------------------------|---------------------------------|-------------------------------------|------------------|
//! | Title     | `TIT2`                   | `TITLE`                         | `©nam`                              | `Title`          |
//! | Artist    | `TPE1`                   | `ARTIST`                        | `©ART`                              | `Artist`         |
//! | Album     | `TALB`                   | `ALBUM`                         | `©alb`                              | `Album`          |
//! | Genre     | `TCON`                   | `GENRE`                         | `©gen`                              | `Genre`          |
//! | BPM       | `TBPM`, **integer**      | `BPM`, text                     | `----:com.apple.iTunes:BPM`, text   | unsupported      |
//! | Key       | `TKEY`                   | `INITIALKEY`                    | `----:com.apple.iTunes:initialkey`  | unsupported      |
//! | Rating    | `POPM` per email¹        | `RATING`, 0.0–1.0               | `rate`, integer 1–5                 | unsupported²     |
//! | Comment   | `COMM`                   | `COMMENT`                       | `©cmt`                              | `Comment`        |
//! | Year      | `TDRC`                   | `YEAR`                          | `©day`                              | `Year`           |
//! | Track no. | `TRCK`                   | `TRACKNUMBER`                   | `trkn`                              | `Track`          |
//! | Disc no.  | `TPOS`                   | `DISCNUMBER`                    | `disk`                              | `Disc`           |
//! | Color     | `COLOR`                  | `COLOR`                         | `----:com.apple.iTunes:COLOR`       | `Color`          |
//!
//! ¹ ID3v2 keeps the rating in a binary `POPM` frame, which is keyed by the
//! email of the app that wrote it. Multiple frames are legal, so Mixar mirrors
//! the rating into one frame per writer and each app reads its own. Picard's
//! frame goes through lofty's provider (`round(star * 51)`), while every other
//! mirrored frame uses the stepped `1/64/128/196/255` set
//! ([`crate::rating`]). The stepped set is also what a re-pushed foreign frame
//! gets, so a Serato/MediaMonkey frame keeps its exact byte across a save.
//!
//! ² APE's key map has no rating entry in lofty (nor in the TagLib table Mixar
//! follows), so the field stays unsupported there rather than writing an
//! unreadable `RATING` key.
//!
//! Reading is wider than writing: Vorbis/MP4 text is accepted as normalized
//! `0.0–1.0`, stars `1–5`, a 0–100 scale, or a raw POPM byte. `POPM` frames and
//! MP4 `rate` are mapped through lofty's rating providers ([`crate::rating`]),
//! which read a known email on its own scale and every other email (including
//! an empty one) on the linear 51 scale. lofty's `StarRating` has no "unrated"
//! value, so a stored `0` reads as one star.
//!
//! The BPM/key rows follow Mixxx's write-back (same Vorbis keys, same MP4
//! freeform atoms), so DJ software reads them back.
//!
//! Lossiness:
//!
//! - ID3v2 `TBPM` is an integer frame, so a fractional BPM is rounded (reported
//!   as [`FieldWrite::Rounded`]). Mixxx and Mixed In Key round the same way. The
//!   database keeps the exact value; `library.db` stays authoritative.
//! - MP4 gets the freeform `BPM` atom rather than the integer `tmpo` atom: the
//!   freeform field is what Mixed In Key / Serato / Traktor write and Mixxx reads
//!   first, and lofty can only emit text atoms.
//! - APE tags have no BPM/key mapping in the TagLib/lofty table, so those two
//!   fields are reported [`FieldWrite::Unsupported`] there; the text fields work.
//! - Only the recommended keys above are written; legacy aliases (`KEY`,
//!   `TEMPO`, `----:com.apple.iTunes:KEY`) keep whatever they held.
//!
//! Native NI Stem containers (`*.stem.mp4`) are reported
//! [`FieldWrite::Refused`] and left byte-identical: they are multi-track MP4s
//! whose `stem` manifest Mixar does not own, so writing an `ilst` through
//! lofty's single-tag path would be a guess at which track's tag is meant.

use std::borrow::Cow;
use std::fs::{self, File};
use std::io::{Seek, SeekFrom};
use std::path::{Path, PathBuf};

use lofty::config::{ParseOptions, WriteOptions};
use lofty::file::{AudioFile, FileType, TaggedFileExt};
use lofty::flac::FlacFile;
use lofty::id3::v2::{Frame as Id3Frame, FrameFlags, GeneralEncapsulatedObject, Id3v2Tag};
use lofty::mp4::{Atom, AtomData, AtomIdent, Mp4File};
use lofty::ogg::tag::VorbisComments;
use lofty::probe::Probe;
use lofty::tag::items::popularimeter::Popularimeter;
use lofty::tag::{ItemKey, ItemValue, MergeTag, SplitTag, Tag, TagExt, TagItem, TagType};

use crate::paths::is_stem_path;
use crate::serato;
use crate::serato::write::{FramePatch, SeratoWritePlan};
use crate::serato::{
    SeratoFrame, SeratoFrameKind, SeratoPayload, SeratoWriteKind, SeratoWriteSnapshot,
};

/// One writable tag field.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum TagField {
    /// Track title.
    Title,
    /// Primary artist.
    Artist,
    /// Album name.
    Album,
    /// Genre.
    Genre,
    /// Beats per minute.
    Bpm,
    /// Initial key, in Mixar's canonical musical notation (`"Am"`, `"F#m"`).
    Key,
    /// Star rating 1–5 (`POPM`, `RATING`, `rate`).
    Rating,
    /// Free-form comment.
    Comment,
    /// Release year.
    Year,
    /// Track number within its disc.
    TrackNumber,
    /// Disc number within its release.
    DiscNumber,
    /// Colour label name (`"Pink"` … `"Purple"`).
    Color,
}

impl TagField {
    /// Every writable field, in report order.
    pub const ALL: [Self; 12] = [
        Self::Title,
        Self::Artist,
        Self::Album,
        Self::Genre,
        Self::Bpm,
        Self::Key,
        Self::Rating,
        Self::Comment,
        Self::Year,
        Self::TrackNumber,
        Self::DiscNumber,
        Self::Color,
    ];

    /// Short name for logs.
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Title => "title",
            Self::Artist => "artist",
            Self::Album => "album",
            Self::Genre => "genre",
            Self::Bpm => "bpm",
            Self::Key => "key",
            Self::Rating => "rating",
            Self::Comment => "comment",
            Self::Year => "year",
            Self::TrackNumber => "track_number",
            Self::DiscNumber => "disc_number",
            Self::Color => "color",
        }
    }
}

/// Track information to mirror into a file's tags.
///
/// A patch, not a full row: `None` leaves that field's tag alone, so a caller
/// can pass exactly the values it owns. (`Some("")` / a non-finite BPM are
/// reported as [`FieldWrite::Absent`] and written nowhere.) Removing a tag is
/// not expressible yet — add that when an editor needs to clear a field.
#[derive(Debug, Clone, Default, PartialEq)]
pub struct TrackTags {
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
    /// Musical key in Mixar's canonical notation (`"Am"`, `"F#m"`) — never Camelot.
    pub key: Option<String>,
    /// Star rating 1–5. `Some(0)` is treated as "unrated" and written nowhere.
    pub rating: Option<u8>,
    /// Free-form comment.
    pub comment: Option<String>,
    /// Release year.
    pub year: Option<u16>,
    /// Track number within its disc. `Some(0)` is treated as absent.
    pub track_number: Option<u16>,
    /// Disc number within its release. `Some(0)` is treated as absent.
    pub disc_number: Option<u16>,
    /// Colour label name (`"Pink"` … `"Purple"`), written to `COLOR`.
    pub color: Option<String>,
}

impl TrackTags {
    /// Whether this patch would touch any field.
    pub fn is_empty(&self) -> bool {
        self.requests().next().is_none()
    }

    /// Requested fields, in [`TagField::ALL`] order. Fields left as `None` are
    /// omitted; unusable values are included and rejected when applied.
    fn requests(&self) -> impl Iterator<Item = Request<'_>> {
        [
            self.title.as_deref().map(Request::Title),
            self.artist.as_deref().map(Request::Artist),
            self.album.as_deref().map(Request::Album),
            self.genre.as_deref().map(Request::Genre),
            self.bpm.map(Request::Bpm),
            self.key.as_deref().map(Request::Key),
            self.rating.map(Request::Rating),
            self.comment.as_deref().map(Request::Comment),
            self.year.map(Request::Year),
            self.track_number.map(Request::TrackNumber),
            self.disc_number.map(Request::DiscNumber),
            self.color.as_deref().map(Request::Color),
        ]
        .into_iter()
        .flatten()
    }
}

/// A requested field with its value. Carrying the field in the variant keeps
/// [`apply`] a single exhaustive match.
#[derive(Debug, Clone, Copy, PartialEq)]
enum Request<'a> {
    Title(&'a str),
    Artist(&'a str),
    Album(&'a str),
    Genre(&'a str),
    Bpm(f64),
    Key(&'a str),
    Rating(u8),
    Comment(&'a str),
    Year(u16),
    TrackNumber(u16),
    DiscNumber(u16),
    Color(&'a str),
}

impl Request<'_> {
    fn field(&self) -> TagField {
        match self {
            Self::Title(_) => TagField::Title,
            Self::Artist(_) => TagField::Artist,
            Self::Album(_) => TagField::Album,
            Self::Genre(_) => TagField::Genre,
            Self::Bpm(_) => TagField::Bpm,
            Self::Key(_) => TagField::Key,
            Self::Rating(_) => TagField::Rating,
            Self::Comment(_) => TagField::Comment,
            Self::Year(_) => TagField::Year,
            Self::TrackNumber(_) => TagField::TrackNumber,
            Self::DiscNumber(_) => TagField::DiscNumber,
            Self::Color(_) => TagField::Color,
        }
    }
}

/// Tag container a file's information is written into.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum TagContainer {
    /// ID3v2 (MP3, WAV, AIFF, AAC).
    Id3v2,
    /// Vorbis comments (FLAC, Ogg Vorbis, Opus, Speex).
    VorbisComments,
    /// MP4/M4A `ilst` atoms.
    Mp4Ilst,
    /// APE tags (Monkey's Audio, WavPack, Musepack).
    Ape,
}

impl TagContainer {
    /// Container for a lofty tag type, or `None` for types Mixar never writes.
    pub fn of(tag_type: TagType) -> Option<Self> {
        match tag_type {
            TagType::Id3v2 => Some(Self::Id3v2),
            TagType::VorbisComments => Some(Self::VorbisComments),
            TagType::Mp4Ilst => Some(Self::Mp4Ilst),
            TagType::Ape => Some(Self::Ape),
            TagType::Id3v1 | TagType::RiffInfo | TagType::AiffText => None,
            // `TagType` is `#[non_exhaustive]`: unknown containers are not writable.
            _ => None,
        }
    }

    /// Short name for logs.
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Id3v2 => "id3v2",
            Self::VorbisComments => "vorbis_comments",
            Self::Mp4Ilst => "mp4_ilst",
            Self::Ape => "ape",
        }
    }
}

/// Outcome for one written field.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum FieldWrite {
    /// Stored verbatim.
    Written,
    /// Stored rounded into an integer-only frame (ID3v2 `TBPM`).
    Rounded {
        /// Value actually stored.
        stored: i64,
    },
    /// The file already carried the wanted value; nothing was rewritten.
    Unchanged,
    /// The container has no field for this datum (APE has no BPM/key), or the
    /// file type has no writable tag at all.
    Unsupported,
    /// The file shape is not safe to rewrite (native Stem container — see the
    /// module docs).
    Refused,
    /// The requested value was empty or unusable (blank text, non-finite or
    /// non-positive BPM); nothing was written.
    Absent,
}

/// What a [`write_track_tags`] call did.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct TagWriteReport {
    /// Container targeted, or `None` when the file type has no writable tag.
    pub container: Option<TagContainer>,
    /// Outcome per requested field, in [`TagField::ALL`] order. Fields the caller
    /// left as `None` are absent from the list.
    pub fields: Vec<(TagField, FieldWrite)>,
}

impl TagWriteReport {
    /// Whether the file on disk was rewritten.
    pub fn wrote(&self) -> bool {
        self.fields
            .iter()
            .any(|(_, outcome)| matches!(outcome, FieldWrite::Written | FieldWrite::Rounded { .. }))
    }

    /// Outcome for one field, when it was requested.
    pub fn outcome(&self, field: TagField) -> Option<FieldWrite> {
        self.fields
            .iter()
            .find(|(candidate, _)| *candidate == field)
            .map(|(_, outcome)| *outcome)
    }

    /// Report where every requested field has `outcome`.
    fn all(container: Option<TagContainer>, fields: &[TagField], outcome: FieldWrite) -> Self {
        Self {
            container,
            fields: fields.iter().map(|field| (*field, outcome)).collect(),
        }
    }
}

/// Write track information into `path`'s tags.
///
/// Reads the file, updates only the fields set in [`TrackTags`] that differ from
/// what is already stored, and rewrites the file only when something changed.
/// Errors are I/O or parse failures; per-field outcomes (unsupported container,
/// rounding, refusal) come back in the report instead.
pub fn write_track_tags(path: &Path, tags: &TrackTags) -> anyhow::Result<TagWriteReport> {
    Ok(write_track_payload(path, tags, None)?.track)
}

/// What a [`write_track_payload`] call did.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PayloadWriteReport {
    /// Ordinary tag fields, exactly as [`write_track_tags`] reports them.
    pub track: TagWriteReport,
    /// Outcome per requested Serato kind, in [`SeratoWriteKind::ALL`] order.
    pub serato: Vec<(SeratoWriteKind, FieldWrite)>,
}

impl PayloadWriteReport {
    /// Whether the file on disk was rewritten.
    pub fn wrote(&self) -> bool {
        self.track.wrote()
            || self.serato.iter().any(|(_, outcome)| {
                matches!(outcome, FieldWrite::Written | FieldWrite::Rounded { .. })
            })
    }

    /// Outcome for one Serato kind, when it was requested.
    pub fn serato_outcome(&self, kind: SeratoWriteKind) -> Option<FieldWrite> {
        self.serato
            .iter()
            .find(|(candidate, _)| *candidate == kind)
            .map(|(_, outcome)| *outcome)
    }
}

/// Write track information and adopted Serato performance data into one file.
///
/// The ordinary fields behave exactly like [`write_track_tags`]. `serato`
/// additionally patches the vendor frames the file already carries; a `None`
/// (or empty) snapshot leaves them untouched, and so does every ordinary-only
/// call. The ordinary fields and the vendor frames land in one atomic
/// replacement: a copy is written, verified and only then renamed over the
/// original, so a failure at any point leaves the file byte-identical.
pub fn write_track_payload(
    path: &Path,
    tags: &TrackTags,
    serato: Option<&SeratoWriteSnapshot>,
) -> anyhow::Result<PayloadWriteReport> {
    // The probe below converts `POPM` frames through the process-wide rating
    // provider, and the save converts them back, so install it up front.
    crate::rating::install();
    let requests: Vec<Request<'_>> = tags.requests().collect();
    let fields: Vec<TagField> = requests.iter().map(Request::field).collect();

    // Plan the vendor patches first. The work is pure and in-memory, but it
    // must read the current file to see which descriptors exist; an unsafe or
    // ambiguous shape refuses the whole call before anything is staged.
    let planned = match serato.filter(|snapshot| !snapshot.is_empty()) {
        Some(snapshot) => {
            let payload = serato::read_file_serato(path)?;
            let plan = serato::write::plan(&payload, snapshot)?;
            Some((payload, plan))
        }
        None => None,
    };
    let serato_outcomes = planned
        .as_ref()
        .map(|(_, plan)| plan.outcomes.clone())
        .unwrap_or_default();
    let serato_changes = planned.as_ref().is_some_and(|(_, plan)| plan.wrote());

    if requests.is_empty() && !serato_changes {
        return Ok(PayloadWriteReport {
            track: TagWriteReport {
                container: None,
                fields: Vec::new(),
            },
            serato: serato_outcomes,
        });
    }

    // `.stem.mp4` files are multi-track MP4s carrying the NI `stem` manifest.
    if is_stem_path(path) {
        return Ok(PayloadWriteReport {
            track: TagWriteReport::all(None, &fields, FieldWrite::Refused),
            serato: serato_outcomes
                .into_iter()
                .map(|(kind, _)| (kind, FieldWrite::Refused))
                .collect(),
        });
    }

    // Guess the container from the file head only: a FLAC/MP4 tag is written
    // through its concrete typed tag below, never through the generic `Tag`
    // that drops format-specific keys and atoms.
    let probe = Probe::open(path)
        .map_err(|e| anyhow::anyhow!("open {}: {e}", path.display()))?
        .guess_file_type()
        .map_err(|e| anyhow::anyhow!("read {}: {e}", path.display()))?;
    let Some(file_type) = probe.file_type() else {
        anyhow::bail!("open {}: unrecognized audio container", path.display());
    };
    let container = TagContainer::of(file_type.primary_tag_type());
    let Some(container) = container else {
        return Ok(PayloadWriteReport {
            track: TagWriteReport::all(None, &fields, FieldWrite::Unsupported),
            serato: serato_outcomes
                .into_iter()
                .map(|(kind, _)| (kind, FieldWrite::Unsupported))
                .collect(),
        });
    };

    let tag_type = file_type.primary_tag_type();
    if !file_type.tag_support(tag_type).is_writable() {
        if serato_changes {
            anyhow::bail!(
                "{} has no writable tag for the vendor frames",
                path.display()
            );
        }
        return Ok(PayloadWriteReport {
            track: TagWriteReport::all(Some(container), &fields, FieldWrite::Unsupported),
            serato: serato_outcomes
                .into_iter()
                .map(|(kind, _)| (kind, FieldWrite::Unsupported))
                .collect(),
        });
    }

    if file_type == FileType::Flac {
        return write_vorbis_payload(path, requests, planned, serato_outcomes);
    }
    if file_type == FileType::Mp4 {
        return write_mp4_payload(path, requests, planned, serato_outcomes);
    }

    let mut tagged = Probe::open(path)
        .map_err(|e| anyhow::anyhow!("open {}: {e}", path.display()))?
        .read()
        .map_err(|e| anyhow::anyhow!("read tags {}: {e}", path.display()))?;
    if tagged.tag(tag_type).is_none() {
        tagged.insert_tag(Tag::new(tag_type));
    }

    let report = {
        let Some(tag) = tagged.tag_mut(tag_type) else {
            return Ok(PayloadWriteReport {
                track: TagWriteReport::all(Some(container), &fields, FieldWrite::Unsupported),
                serato: serato_outcomes
                    .into_iter()
                    .map(|(kind, _)| (kind, FieldWrite::Unsupported))
                    .collect(),
            });
        };
        apply_requests(
            tag,
            container,
            requests,
            tag_type == TagType::VorbisComments,
        )
    };

    let Some((before, plan)) = planned else {
        if report.wrote() {
            stage_ordinary_write(path, &tagged, None)?;
        }
        return Ok(PayloadWriteReport {
            track: report,
            serato: serato_outcomes,
        });
    };
    if !plan.wrote() {
        if report.wrote() {
            stage_ordinary_write(path, &tagged, Some((&before, &plan)))?;
        }
        return Ok(PayloadWriteReport {
            track: report,
            serato: serato_outcomes,
        });
    }
    if tag_type != TagType::Id3v2 {
        anyhow::bail!(
            "{} would need an ID3v2 tag for the vendor frames",
            path.display()
        );
    }

    // Apply the ordinary fields to the generic tag (above), then recover the
    // concrete ID3v2 tag so the GEOB payloads can be patched without guessing
    // which frame a description belongs to.
    let tag = tagged
        .remove(TagType::Id3v2)
        .ok_or_else(|| anyhow::anyhow!("{} lost its ID3v2 tag", path.display()))?;
    let mut id3 = Id3v2Tag::from(tag);

    // Lofty upgrades v2.2/v2.3 tags to v2.4 in memory; keep the version the
    // file already used instead of silently changing it.
    let mut options = WriteOptions::default();
    if serato::id3v2_major(path)? == Some(3) {
        options = options.use_id3v23(true);
    }
    apply_frame_patches(&mut id3, &plan.patches, options)?;
    stage_id3_write(path, &id3, options, &before, &plan)?;
    Ok(PayloadWriteReport {
        track: report,
        serato: serato_outcomes,
    })
}

/// Apply ordinary fields to a generic tag, then collapse a per-app Vorbis
/// rating alias into the plain normalized value the reader prefers.
fn apply_requests(
    tag: &mut Tag,
    container: TagContainer,
    requests: Vec<Request<'_>>,
    collapse_vorbis: bool,
) -> TagWriteReport {
    let report = TagWriteReport {
        container: Some(container),
        fields: requests
            .into_iter()
            .map(|request| {
                let field = request.field();
                (field, apply(tag, request))
            })
            .collect(),
    };
    if collapse_vorbis && report.wrote() {
        // `RATING:<email>` is a per-app Vorbis rating (Picard writes them).
        // lofty's split turns it into its internal `email|stars|counter`
        // text, which its writer would emit verbatim under plain `RATING` —
        // a value no other reader can parse. Rewrite it as the plain
        // normalized float instead, so the star survives the save.
        collapse_vorbis_rating_aliases(tag);
    }
    report
}

fn is_vorbis_rating_key(key: &str) -> bool {
    let upper = key.to_ascii_uppercase();
    upper == "RATING" || upper.starts_with("RATING:")
}

/// Put the rating back into the typed Vorbis tag after `MergeTag` dropped a
/// plain `RATING` (it only understands lofty's internal alias text).
fn restore_vorbis_rating(
    comments: &mut VorbisComments,
    generic: &Tag,
    original: &[(String, String)],
    wrote: bool,
) {
    let keys: Vec<String> = comments
        .items()
        .filter(|(key, _)| is_vorbis_rating_key(key))
        .map(|(key, _)| key.to_string())
        .collect();
    for key in keys {
        let _ = comments.remove(&key).count();
    }
    if wrote {
        // The generic tag already collapsed an alias to the plain `0.0–1.0`
        // form (`apply_requests` does that whenever anything was written).
        if let Some(value) = generic.get_string(ItemKey::Popularimeter) {
            if !value.contains('|') {
                comments.insert("RATING".to_string(), value.to_string());
            }
        }
        return;
    }
    // A Serato-only write must leave the rating exactly as it was.
    for (key, value) in original {
        comments.push(key.clone(), value.clone());
    }
}

/// Write ordinary Vorbis fields and Serato patches into one staged FLAC copy.
fn write_vorbis_payload(
    path: &Path,
    requests: Vec<Request<'_>>,
    planned: Option<(SeratoPayload, SeratoWritePlan)>,
    serato_outcomes: Vec<(SeratoWriteKind, FieldWrite)>,
) -> anyhow::Result<PayloadWriteReport> {
    let mut source =
        File::open(path).map_err(|e| anyhow::anyhow!("open {}: {e}", path.display()))?;
    let mut flac = FlacFile::read_from(&mut source, ParseOptions::new().read_properties(false))
        .map_err(|e| anyhow::anyhow!("read tags {}: {e}", path.display()))?;

    let comments = flac.vorbis_comments().cloned().unwrap_or_default();
    // `SplitTag` consumes a plain `RATING`, and `MergeTag` only understands
    // lofty's internal `email|stars|counter` form, so keep the original rating
    // items to restore them (or overwrite them with the collapsed value).
    let original_ratings: Vec<(String, String)> = comments
        .items()
        .filter(|(key, _)| is_vorbis_rating_key(key))
        .map(|(key, value)| (key.to_string(), value.to_string()))
        .collect();
    let (remainder, mut generic) = comments.split_tag();
    let report = apply_requests(&mut generic, TagContainer::VorbisComments, requests, true);
    let mut comments = remainder.merge_tag(generic.clone());
    restore_vorbis_rating(&mut comments, &generic, &original_ratings, report.wrote());

    let plan = planned.as_ref().map(|(_, plan)| plan);
    if let Some(plan) = plan {
        for patch in &plan.patches {
            let (key, value) = serato::xiph_mp4::flac_stored_value(patch.kind, &patch.payload)
                .ok_or_else(|| {
                    anyhow::anyhow!(
                        "{} cannot be stored in a FLAC Vorbis comment",
                        descriptor_name(patch.kind)
                    )
                })?;
            comments.insert(key.to_string(), value);
        }
    }

    let wrote_serato = plan.is_some_and(SeratoWritePlan::wrote);
    if !report.wrote() && !wrote_serato {
        return Ok(PayloadWriteReport {
            track: report,
            serato: serato_outcomes,
        });
    }

    flac.set_vorbis_comments(comments);
    // `FlacFile::write_to` unconditionally re-saves the ID3v2 tag it read, but
    // that tag is read-only on FLAC and every write would fail. The Vorbis
    // writer already preserves a leading ID3v2 prefix on disk, so drop only the
    // in-memory copy.
    let _ = flac.remove_id3v2();
    // Lofty drops non-UTF-8 Vorbis values while reading; re-add the malformed
    // ones byte-for-byte after the tag library has written the staged copy.
    let malformed = serato::xiph_mp4::flac_malformed_items(path)?;
    let target = TargetFile::capture(path)?;
    let verify = planned.as_ref().map(|(before, plan)| (before, plan));
    staged_replace(
        target,
        |temp_path, _file| {
            flac.save_to_path(temp_path, WriteOptions::default())
                .map_err(|e| anyhow::anyhow!("write tags {}: {e}", temp_path.display()))?;
            serato::xiph_mp4::restore_flac_malformed_items(temp_path, &malformed)
        },
        |temp_path| {
            verify_staged_serato_if_planned(temp_path, path, verify)?;
            serato::xiph_mp4::verify_flac_malformed_items(temp_path, &malformed)
        },
    )?;

    Ok(PayloadWriteReport {
        track: report,
        serato: serato_outcomes,
    })
}

/// Write ordinary MP4 fields and Serato patches into one staged copy.
fn write_mp4_payload(
    path: &Path,
    requests: Vec<Request<'_>>,
    planned: Option<(SeratoPayload, SeratoWritePlan)>,
    serato_outcomes: Vec<(SeratoWriteKind, FieldWrite)>,
) -> anyhow::Result<PayloadWriteReport> {
    let mut source =
        File::open(path).map_err(|e| anyhow::anyhow!("open {}: {e}", path.display()))?;
    let mut mp4 = Mp4File::read_from(&mut source, ParseOptions::new().read_properties(false))
        .map_err(|e| anyhow::anyhow!("read tags {}: {e}", path.display()))?;

    let ilst = mp4.ilst().cloned().unwrap_or_default();
    let (remainder, mut generic) = ilst.split_tag();
    let report = apply_requests(&mut generic, TagContainer::Mp4Ilst, requests, false);
    let mut ilst = remainder.merge_tag(generic);

    let plan = planned.as_ref().map(|(_, plan)| plan);
    if let Some(plan) = plan {
        for patch in &plan.patches {
            let (name, value) = serato::xiph_mp4::mp4_stored_value(patch.kind, &patch.payload)
                .ok_or_else(|| {
                    anyhow::anyhow!(
                        "{} cannot be stored in an MP4 freeform atom",
                        descriptor_name(patch.kind)
                    )
                })?;
            ilst.replace_atom(Atom::new(
                AtomIdent::Freeform {
                    mean: Cow::Borrowed(serato::SERATO_DJ_MEAN),
                    name: Cow::Owned(name.to_string()),
                },
                AtomData::UTF8(value),
            ));
        }
    }

    let wrote_serato = plan.is_some_and(SeratoWritePlan::wrote);
    if !report.wrote() && !wrote_serato {
        return Ok(PayloadWriteReport {
            track: report,
            serato: serato_outcomes,
        });
    }

    mp4.set_ilst(ilst);
    let target = TargetFile::capture(path)?;
    let verify = planned.as_ref().map(|(before, plan)| (before, plan));
    staged_replace(
        target,
        |temp_path, _file| {
            mp4.save_to_path(temp_path, WriteOptions::default())
                .map_err(|e| anyhow::anyhow!("write tags {}: {e}", temp_path.display()))
        },
        |temp_path| verify_staged_serato_if_planned(temp_path, path, verify),
    )?;

    Ok(PayloadWriteReport {
        track: report,
        serato: serato_outcomes,
    })
}

/// Replace the targeted GEOB frames' object data in one concrete ID3v2 tag.
///
/// Every requested descriptor must be found exactly once; a frame whose flags
/// would make its data unreadable (compression, encryption, grouping, a data
/// length indicator) refuses the whole write instead of emitting a frame that
/// lies about its own length.
fn apply_frame_patches(
    tag: &mut Id3v2Tag,
    patches: &[FramePatch],
    options: WriteOptions,
) -> anyhow::Result<()> {
    let mut applied = vec![false; patches.len()];
    let mut failure: Option<anyhow::Error> = None;

    tag.retain_mut(|frame| {
        let Id3Frame::Binary(binary) = frame else {
            return true;
        };
        if binary.id().as_str() != "GEOB" {
            return true;
        }
        let flags = binary.flags();
        let Ok(object) = GeneralEncapsulatedObject::parse(&binary.data, flags) else {
            return true;
        };
        let Some(description) = object.descriptor.clone().filter(|d| !d.is_empty()) else {
            return true;
        };
        let Some(kind) = descriptor_kind(&description) else {
            return true;
        };
        let Some(index) = patches.iter().position(|patch| patch.kind == kind) else {
            return true;
        };
        if applied[index] {
            failure = Some(anyhow::anyhow!(
                "duplicated {description} frame; refusing to rewrite vendor frames"
            ));
            return true;
        }
        if flags.compression || flags.encryption.is_some() {
            failure = Some(anyhow::anyhow!(
                "{description} frame is compressed or encrypted; refusing to rewrite it"
            ));
            return true;
        }
        applied[index] = true;
        let mut updated = object;
        updated.data = patches[index].payload.clone();
        match updated.as_bytes(options) {
            Ok(bytes) => {
                binary.data = bytes.into();
                // The payload changed, so any length indicator, grouping or
                // unsync flag from the old frame no longer describes it.
                binary.set_flags(FrameFlags::default());
            }
            Err(err) => {
                failure = Some(anyhow::anyhow!(
                    "{description} frame could not be re-encoded: {err}"
                ));
            }
        }
        true
    });

    if let Some(err) = failure {
        return Err(err);
    }
    if let Some(missing) = patches
        .iter()
        .zip(applied.iter())
        .find(|(_, applied)| !**applied)
        .map(|(patch, _)| patch.kind)
    {
        anyhow::bail!("{} frame is missing from the tag", descriptor_name(missing));
    }
    Ok(())
}

fn descriptor_kind(description: &str) -> Option<SeratoFrameKind> {
    match description {
        "Serato Markers2" => Some(SeratoFrameKind::Markers2),
        "Serato Markers_" => Some(SeratoFrameKind::MarkersLegacy),
        "Serato BeatGrid" => Some(SeratoFrameKind::BeatGrid),
        _ => None,
    }
}

fn descriptor_name(kind: SeratoFrameKind) -> &'static str {
    match kind {
        SeratoFrameKind::Markers2 => "Serato Markers2",
        SeratoFrameKind::MarkersLegacy => "Serato Markers_",
        SeratoFrameKind::BeatGrid => "Serato BeatGrid",
        SeratoFrameKind::MikCuePoints => "CuePoints",
        SeratoFrameKind::MikKey => "Key",
    }
}

// ---------------------------------------------------------------------------
// Atomic replacement
// ---------------------------------------------------------------------------

/// A file that must not change while a tag rewrite is staged beside it.
struct TargetFile {
    path: PathBuf,
    len: u64,
    modified: Option<std::time::SystemTime>,
    #[cfg(unix)]
    identity: (u64, u64),
}

impl TargetFile {
    /// Snapshot the identity of a file that is safe to replace atomically.
    ///
    /// Symlinks, directories, read-only files and files with extra hard links
    /// are refused: replacing any of them would change link semantics or
    /// permissions the user did not ask to change.
    fn capture(path: &Path) -> anyhow::Result<Self> {
        let link = fs::symlink_metadata(path)
            .map_err(|e| anyhow::anyhow!("stat {}: {e}", path.display()))?;
        if link.file_type().is_symlink() {
            anyhow::bail!("{} is a symlink; refusing to replace it", path.display());
        }
        if !link.is_file() {
            anyhow::bail!("{} is not a regular file", path.display());
        }
        let metadata =
            fs::metadata(path).map_err(|e| anyhow::anyhow!("stat {}: {e}", path.display()))?;
        if metadata.permissions().readonly() {
            anyhow::bail!("{} is read-only", path.display());
        }
        #[cfg(unix)]
        let identity = {
            use std::os::unix::fs::MetadataExt;
            let links = metadata.nlink();
            if links > 1 {
                anyhow::bail!(
                    "{} has {links} hard links; refusing to replace one of them",
                    path.display()
                );
            }
            (metadata.dev(), metadata.ino())
        };
        Ok(Self {
            path: path.to_path_buf(),
            len: metadata.len(),
            modified: metadata.modified().ok(),
            #[cfg(unix)]
            identity,
        })
    }

    /// Whether the original file is still the same, unchanged file.
    fn unchanged(&self) -> bool {
        let Ok(metadata) = fs::symlink_metadata(&self.path) else {
            return false;
        };
        if !metadata.is_file() || metadata.len() != self.len {
            return false;
        }
        if metadata.modified().ok() != self.modified {
            return false;
        }
        #[cfg(unix)]
        {
            use std::os::unix::fs::MetadataExt;
            if (metadata.dev(), metadata.ino()) != self.identity {
                return false;
            }
        }
        true
    }
}

/// Staging step that can be made to fail in tests.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) enum FaultPoint {
    AfterCopy,
    AfterSave,
    AfterSync,
    AfterVerify,
    BeforePersist,
}

#[cfg(test)]
thread_local! {
    static FAULT: std::cell::Cell<Option<FaultPoint>> = const { std::cell::Cell::new(None) };
}

/// Inject (or clear) one staged-write failure on this thread.
#[cfg(test)]
pub(crate) fn inject_fault(point: Option<FaultPoint>) {
    FAULT.with(|slot| slot.set(point));
}

fn fault(point: FaultPoint) -> anyhow::Result<()> {
    #[cfg(test)]
    if FAULT.with(|slot| slot.get() == Some(point)) {
        anyhow::bail!("injected failure at {point:?}");
    }
    #[cfg(not(test))]
    let _ = point;
    Ok(())
}

/// Write, verify and atomically replace `target`.
///
/// The temporary file lives in the target's own directory so the final rename
/// is atomic, and it is removed on every failure path: only a successful
/// `persist` changes the original file.
fn staged_replace(
    target: TargetFile,
    write: impl FnOnce(&Path, &mut File) -> anyhow::Result<()>,
    verify: impl FnOnce(&Path) -> anyhow::Result<()>,
) -> anyhow::Result<()> {
    let directory = target
        .path
        .parent()
        .filter(|parent| !parent.as_os_str().is_empty())
        .map(Path::to_path_buf)
        .unwrap_or_else(|| PathBuf::from("."));
    let mut temp = tempfile::Builder::new()
        .prefix(".mixar-tags-")
        .tempfile_in(&directory)
        .map_err(|e| anyhow::anyhow!("create a temporary file in {}: {e}", directory.display()))?;

    {
        let mut source = File::open(&target.path)
            .map_err(|e| anyhow::anyhow!("open {}: {e}", target.path.display()))?;
        std::io::copy(&mut source, temp.as_file_mut())
            .map_err(|e| anyhow::anyhow!("copy {}: {e}", target.path.display()))?;
    }
    temp.as_file()
        .set_permissions(fs::metadata(&target.path)?.permissions())?;
    temp.as_file_mut().sync_all()?;
    fault(FaultPoint::AfterCopy)?;

    let temp_path = temp.path().to_path_buf();
    write(&temp_path, temp.as_file_mut())?;
    fault(FaultPoint::AfterSave)?;
    temp.as_file_mut().sync_all()?;
    fault(FaultPoint::AfterSync)?;

    verify(&temp_path)?;
    fault(FaultPoint::AfterVerify)?;

    if !target.unchanged() {
        anyhow::bail!(
            "{} changed while its tags were staged; leaving it untouched",
            target.path.display()
        );
    }
    fault(FaultPoint::BeforePersist)?;

    temp.persist(&target.path)
        .map_err(|e| anyhow::anyhow!("replace {}: {}", target.path.display(), e.error))?;
    Ok(())
}

/// Stage an ordinary-only tags rewrite through Lofty.
///
/// When a Serato snapshot was supplied but produced no patch, the same
/// preservation verification as a combined write still runs: an ordinary tag
/// rewrite must not drop untouched vendor carriers.
fn stage_ordinary_write(
    path: &Path,
    tagged: &lofty::file::TaggedFile,
    verify: Option<(&SeratoPayload, &SeratoWritePlan)>,
) -> anyhow::Result<()> {
    let target = TargetFile::capture(path)?;
    staged_replace(
        target,
        |temp_path, _file| {
            tagged
                .save_to_path(temp_path, WriteOptions::default())
                .map_err(|e| anyhow::anyhow!("write tags {}: {e}", temp_path.display()))
        },
        |temp_path| verify_staged_serato_if_planned(temp_path, path, verify),
    )
}

/// Stage a combined ordinary + Serato rewrite of one concrete ID3v2 tag.
fn stage_id3_write(
    path: &Path,
    tag: &Id3v2Tag,
    options: WriteOptions,
    before: &SeratoPayload,
    plan: &SeratoWritePlan,
) -> anyhow::Result<()> {
    let target = TargetFile::capture(path)?;
    staged_replace(
        target,
        |temp_path, file| {
            file.seek(SeekFrom::Start(0))?;
            tag.save_to(file, options)
                .map_err(|e| anyhow::anyhow!("write tags {}: {e}", temp_path.display()))
        },
        |temp_path| verify_staged_serato(temp_path, path, before, plan),
    )
}

/// Run the vendor-frame verification when this write planned one.
fn verify_staged_serato_if_planned(
    temp_path: &Path,
    before_path: &Path,
    verify: Option<(&SeratoPayload, &SeratoWritePlan)>,
) -> anyhow::Result<()> {
    match verify {
        Some((before, plan)) => verify_staged_serato(temp_path, before_path, before, plan),
        None => Ok(()),
    }
}

/// Re-read the staged copy and confirm the vendor frames landed as planned.
///
/// Every frame this write did not own must come back with the same decoded
/// payload, and every patched frame must decode to exactly the planned payload;
/// anything else aborts the replacement while the original file is still
/// untouched. A tag library may legitimately re-envelope an untouched carrier
/// (re-wrap base64, drop a trailing NUL) without changing what it means, so only
/// undecodable frames are compared by their raw stored bytes.
fn verify_staged_serato(
    temp_path: &Path,
    before_path: &Path,
    before: &SeratoPayload,
    plan: &SeratoWritePlan,
) -> anyhow::Result<()> {
    let after = serato::read_file_serato(temp_path)?;
    if plan.wrote() && !after.scan_complete {
        anyhow::bail!("staged tag could not be read back completely");
    }
    for patch in &plan.patches {
        let found = after
            .frames
            .iter()
            .find(|frame| frame.kind == patch.kind)
            .filter(|frame| frame.status == crate::serato::FrameStatus::Valid);
        match found {
            Some(frame) if frame.payload == patch.payload => {}
            _ => anyhow::bail!(
                "staged {} frame does not carry the requested data",
                descriptor_name(patch.kind)
            ),
        }
    }
    if let Some(kind) = unpreserved_frame_kind(before, &after, plan) {
        anyhow::bail!(
            "staged {} frame changed but was not part of the write",
            descriptor_name(kind)
        );
    }

    // The recognized frames above are not the whole carrier: unknown
    // `com.serato.dj` atoms and `SERATO_*` Vorbis items are not modeled by the
    // reader, so compare their raw values separately. A tag library that drops
    // one of them must abort the replacement.
    let before_foreign = serato::xiph_mp4::foreign_serato_values(before_path)?;
    let after_foreign = serato::xiph_mp4::foreign_serato_values(temp_path)?;
    anyhow::ensure!(
        before_foreign == after_foreign,
        "staged tag changed a foreign Serato value"
    );
    Ok(())
}

/// The comparable value of one frame: its decoded payload when the reader could
/// decode it, otherwise the raw carrier bytes it could not decode.
fn frame_value(frame: &SeratoFrame) -> Vec<u8> {
    match (frame.status, &frame.stored) {
        (crate::serato::FrameStatus::Valid, _) => frame.payload.clone(),
        (crate::serato::FrameStatus::Invalid, Some(stored)) => stored.clone(),
        (crate::serato::FrameStatus::Invalid, None) => frame.payload.clone(),
    }
}

/// The comparable values of one frame kind, sorted so equal multisets compare
/// equal.
fn frame_values(frames: &[SeratoFrame], kind: SeratoFrameKind) -> Vec<Vec<u8>> {
    let mut values: Vec<Vec<u8>> = frames
        .iter()
        .filter(|frame| frame.kind == kind)
        .map(frame_value)
        .collect();
    values.sort();
    values
}

/// First frame kind the write did not patch whose comparable-value multiplicity
/// changed in the staged copy.
///
/// Comparing counts, not membership, matters: two identical untouched frames
/// must not both be satisfied by one surviving carrier.
fn unpreserved_frame_kind(
    before: &SeratoPayload,
    after: &SeratoPayload,
    plan: &SeratoWritePlan,
) -> Option<SeratoFrameKind> {
    let mut kinds: Vec<SeratoFrameKind> = Vec::new();
    for kind in before
        .frames
        .iter()
        .map(|frame| frame.kind)
        .chain(after.frames.iter().map(|frame| frame.kind))
    {
        if !kinds.contains(&kind) {
            kinds.push(kind);
        }
    }
    kinds.into_iter().find(|&kind| {
        !plan.patches.iter().any(|patch| patch.kind == kind)
            && frame_values(&before.frames, kind) != frame_values(&after.frames, kind)
    })
}

/// Keep a Vorbis tag's rating readable when it carried a `RATING:<email>` alias.
///
/// lofty represents `RATING:foo@example.com=4` as a popularimeter item whose
/// text is `foo@example.com|4|0`; its Vorbis writer maps that back to plain
/// `RATING` with that internal text, which other software cannot parse. Only the
/// star count is portable, so the alias is replaced with the normalized
/// `0.0–1.0` text Picard and Quod Libet read. That is also what the reader
/// already reported — [`crate::tags`] prefers a popularimeter item over the
/// plain text — so a save leaves the file agreeing with the library row.
fn collapse_vorbis_rating_aliases(tag: &mut Tag) {
    // `ratings()` only parses lofty's internal `email|stars|counter` form, i.e.
    // items that came from `RATING:<email>`; a plain `RATING` never matches.
    let alias_stars = tag
        .ratings()
        .map(|popm| (crate::tags::email_rank(popm.email()), popm.rating() as u8))
        .min_by_key(|(rank, _)| *rank)
        .map(|(_, stars)| stars);
    let Some(stars) = alias_stars else {
        return;
    };
    // Replace every rating item (plain and aliased) with the one plain value:
    // the reader already preferred the alias, so leaving a disagreeing plain
    // item behind would make the next read disagree with what the file now says.
    let removed = tag.take(ItemKey::Popularimeter).count();
    debug_assert!(removed > 0, "ratings() yielded an alias item");
    tag.insert_text(
        ItemKey::Popularimeter,
        format!("{:.1}", f64::from(stars) / 5.0),
    );
}

/// Set one field on `tag`. Pure (no I/O) so the per-container matrix is directly
/// testable.
fn apply(tag: &mut Tag, request: Request<'_>) -> FieldWrite {
    match request {
        Request::Title(value) => apply_text(tag, ItemKey::TrackTitle, value),
        Request::Artist(value) => apply_text(tag, ItemKey::TrackArtist, value),
        Request::Album(value) => apply_text(tag, ItemKey::AlbumTitle, value),
        Request::Genre(value) => apply_text(tag, ItemKey::Genre, value),
        Request::Bpm(bpm) => apply_bpm(tag, bpm),
        Request::Key(value) => apply_text(tag, ItemKey::InitialKey, value),
        Request::Rating(rating) => apply_rating(tag, rating),
        Request::Comment(value) => apply_text(tag, ItemKey::Comment, value),
        Request::Year(year) => apply_year(tag, year),
        Request::TrackNumber(number) => apply_number(tag, ItemKey::TrackNumber, number),
        Request::DiscNumber(number) => apply_number(tag, ItemKey::DiscNumber, number),
        Request::Color(value) => apply_text(tag, ItemKey::Color, value),
    }
}

/// Set a track/disc number, skipping zero (the format's own "unset").
fn apply_number(tag: &mut Tag, key: ItemKey, number: u16) -> FieldWrite {
    if number == 0 {
        return FieldWrite::Absent;
    }
    // "3/12" already carries the number in its leading digits; rewriting it as
    // "3" would silently drop the track total.
    if let Some(existing) = tag.get_string(key) {
        if crate::leading_u16(existing) == Some(number) {
            return FieldWrite::Unchanged;
        }
    }
    apply_text(tag, key, &number.to_string())
}

/// Set the release year in the container's date field.
///
/// ID3v2 has no year frame (lofty maps `YEAR` nowhere) and MP4's field is the
/// `©day` date atom, so those two take `RecordingDate`; Vorbis comments and APE
/// have a dedicated `YEAR`/`Year` field.
fn apply_year(tag: &mut Tag, year: u16) -> FieldWrite {
    if year == 0 {
        return FieldWrite::Absent;
    }
    let key = match tag.tag_type() {
        TagType::Id3v2 | TagType::Mp4Ilst => ItemKey::RecordingDate,
        _ => ItemKey::Year,
    };
    let text = year.to_string();
    // A full date (`2024-05-01`) already carries this year; rewriting it to
    // `2024` would lose the month/day and break the idempotency contract.
    // Vorbis/APE may carry the date under DATE instead of YEAR, and the reader
    // accepts either.
    for existing in [
        tag.get_string(key),
        tag.get_string(ItemKey::RecordingDate),
        tag.get_string(ItemKey::ReleaseDate),
    ]
    .into_iter()
    .flatten()
    {
        if let Some(rest) = existing.trim().strip_prefix(&text) {
            // "2024-05-01" preserves the year, but "1999" must not satisfy 199.
            if !rest.chars().next().is_some_and(|c| c.is_ascii_digit()) {
                return FieldWrite::Unchanged;
            }
        }
    }
    apply_text(tag, key, &text)
}

/// Set the star rating in the container's rating field.
///
/// Vorbis comments follow the Quod Libet / MusicBrainz Picard convention:
/// `RATING` is a decimal between `0.0` and `1.0` (`0.8` = four stars); lofty
/// passes that text through untouched.
///
/// ID3v2 keeps the rating in binary `POPM` frames, one per writer email, so
/// Mixar emits every frame in [`POPM_EMAILS`]: each app reads the frame carrying
/// its own email and scale. Frames with emails Mixar does not mirror (e.g. a
/// Serato reader's own) are left as they are, and each mirrored frame keeps its
/// play counter. A second pass over an unchanged rating matches all mirrored
/// frames and writes nothing.
///
/// MP4 `rate` holds the star count itself; lofty stores popularimeters as
/// `email|stars|counter` text and maps the value through [`crate::rating`].
///
/// APE's key map has no rating entry, so APE stays unsupported.
fn apply_rating(tag: &mut Tag, rating: u8) -> FieldWrite {
    // lofty maps popularimeter values through the process-wide rating provider
    // when it converts the generic tag, so it must be in place before the save.
    crate::rating::install();
    if rating == 0 || rating > 5 {
        return FieldWrite::Absent;
    }
    match tag.tag_type() {
        TagType::Id3v2 => apply_popm(tag, rating),
        TagType::VorbisComments => {
            // Compare the rating the reader would report, not the first stored
            // string: a `RATING:<email>` alias outranks a plain `RATING`, so a
            // raw-text comparison could call this Unchanged while the alias
            // says otherwise (and the alias fold would then save that value).
            if crate::tags::rating_from_tag(tag) == Some(rating) {
                return FieldWrite::Unchanged;
            }
            let text = format!("{:.1}", f64::from(rating) / 5.0);
            if tag.insert_text(ItemKey::Popularimeter, text) {
                FieldWrite::Written
            } else {
                FieldWrite::Unsupported
            }
        }
        TagType::Mp4Ilst => {
            if tag.ratings().any(|popm| popm.rating() as u8 == rating) {
                return FieldWrite::Unchanged;
            }
            if tag.insert_text(ItemKey::Popularimeter, format!("|{rating}|0")) {
                FieldWrite::Written
            } else {
                FieldWrite::Unsupported
            }
        }
        _ => FieldWrite::Unsupported,
    }
}

/// Mirror `rating` into one `POPM` frame per email in [`POPM_EMAILS`].
fn apply_popm(tag: &mut Tag, rating: u8) -> FieldWrite {
    let existing: Vec<Popularimeter<'static>> = tag.ratings().collect();
    let up_to_date = crate::rating::POPM_EMAILS.iter().all(|email| {
        existing
            .iter()
            .any(|popm| popm.email().eq_ignore_ascii_case(email) && popm.rating() as u8 == rating)
    });
    if up_to_date {
        return FieldWrite::Unchanged;
    }

    // Drop the frames we are about to rewrite, keep every other one (another
    // app's reader may own it), then append ours in a stable order.
    let items: Vec<TagItem> = tag.take(ItemKey::Popularimeter).collect();
    for item in items {
        let mirrored = item
            .value()
            .text()
            .and_then(|text| text.split('|').next())
            .is_some_and(|email| {
                crate::rating::POPM_EMAILS
                    .iter()
                    .any(|mirror| mirror.eq_ignore_ascii_case(email))
            });
        if !mirrored {
            tag.push(item);
        }
    }
    for email in crate::rating::POPM_EMAILS {
        let play_counter = existing
            .iter()
            .find(|popm| popm.email().eq_ignore_ascii_case(email))
            .map_or(0, |popm| popm.play_counter);
        tag.push(TagItem::new(
            ItemKey::Popularimeter,
            ItemValue::Text(format!("{email}|{rating}|{play_counter}")),
        ));
    }
    FieldWrite::Written
}

/// Set a plain text field, skipping blank values.
fn apply_text(tag: &mut Tag, key: ItemKey, value: &str) -> FieldWrite {
    let value = value.trim();
    if value.is_empty() {
        return FieldWrite::Absent;
    }
    if tag.get_string(key) == Some(value) {
        return FieldWrite::Unchanged;
    }
    if tag.insert_text(key, value.to_string()) {
        FieldWrite::Written
    } else {
        FieldWrite::Unsupported
    }
}

/// Set the BPM field for `tag`'s container, skipping unusable values.
fn apply_bpm(tag: &mut Tag, bpm: f64) -> FieldWrite {
    if !bpm.is_finite() || bpm <= 0.0 {
        return FieldWrite::Absent;
    }

    match tag.tag_type() {
        // `TBPM` is an integer frame; DJ tools (Mixxx, Mixed In Key) round.
        TagType::Id3v2 => {
            let stored = bpm.round() as i64;
            if existing_bpm_integer(tag) == Some(stored) {
                return FieldWrite::Unchanged;
            }
            if !tag.insert_text(ItemKey::IntegerBpm, stored.to_string()) {
                return FieldWrite::Unsupported;
            }
            if (bpm - stored as f64).abs() > f64::EPSILON {
                FieldWrite::Rounded { stored }
            } else {
                FieldWrite::Written
            }
        }
        // Vorbis `BPM` and the MP4 freeform `BPM` atom are text.
        TagType::VorbisComments | TagType::Mp4Ilst => {
            let text = format_bpm(bpm);
            if tag.get_string(ItemKey::Bpm) == Some(text.as_str()) {
                return FieldWrite::Unchanged;
            }
            if tag.insert_text(ItemKey::Bpm, text) {
                FieldWrite::Written
            } else {
                FieldWrite::Unsupported
            }
        }
        // APE / ID3v1 / RIFF INFO / AIFF text carry no BPM.
        _ => FieldWrite::Unsupported,
    }
}

/// Shortest round-tripping text form: `128.0` → `"128"`, `127.98` → `"127.98"`.
fn format_bpm(bpm: f64) -> String {
    bpm.to_string()
}

/// Existing integer BPM in the tag, from either the integer frame or a text one.
fn existing_bpm_integer(tag: &Tag) -> Option<i64> {
    tag.get_string(ItemKey::IntegerBpm)
        .or_else(|| tag.get_string(ItemKey::Bpm))
        .and_then(|raw| raw.trim().parse::<f64>().ok())
        .map(|bpm| bpm.round() as i64)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::read_file_tags;
    use std::io::Write as _;
    use std::path::PathBuf;

    /// Every field, so a test can assert the whole matrix at once.
    fn full_patch() -> TrackTags {
        TrackTags {
            title: Some("Night Drive".into()),
            artist: Some("Someone".into()),
            album: Some("Some Album".into()),
            genre: Some("House".into()),
            bpm: Some(128.0),
            key: Some("Am".into()),
            rating: Some(4),
            comment: Some("Peak-time".into()),
            year: Some(2024),
            track_number: Some(3),
            disc_number: Some(1),
            color: Some("Pink".into()),
        }
    }

    fn write_minimal_wav(path: &Path) {
        let sample_rate = 8_000u32;
        let pcm = vec![0u8; sample_rate as usize * 2];
        let data_size = pcm.len() as u32;
        let mut file = std::fs::File::create(path).unwrap();
        file.write_all(b"RIFF").unwrap();
        file.write_all(&(36 + data_size).to_le_bytes()).unwrap();
        file.write_all(b"WAVEfmt ").unwrap();
        file.write_all(&16u32.to_le_bytes()).unwrap();
        file.write_all(&1u16.to_le_bytes()).unwrap();
        file.write_all(&1u16.to_le_bytes()).unwrap();
        file.write_all(&sample_rate.to_le_bytes()).unwrap();
        file.write_all(&(sample_rate * 2).to_le_bytes()).unwrap();
        file.write_all(&2u16.to_le_bytes()).unwrap();
        file.write_all(&16u16.to_le_bytes()).unwrap();
        file.write_all(b"data").unwrap();
        file.write_all(&data_size.to_le_bytes()).unwrap();
        file.write_all(&pcm).unwrap();
    }

    /// Minimal standalone FLAC: `fLaC`, STREAMINFO, optional empty VORBIS_COMMENT
    /// block, then frames encoded by the same `flacenc` the stem muxer uses.
    ///
    /// `with_comment` false produces the STREAMINFO-only shape that real encoders
    /// never write but `metaflac --remove-all` does.
    fn write_minimal_flac(path: &Path, with_comment: bool) {
        use flacenc::bitsink::ByteSink;
        use flacenc::component::BitRepr;
        use flacenc::error::Verify;
        use flacenc::source::MemSource;

        let rate = 8_000u32;
        let pcm: Vec<i32> = (0..rate as usize)
            .map(|index| ((index as f32 * 0.05).sin() * 1000.0) as i32)
            .collect();
        let config = flacenc::config::Encoder::default().into_verified().unwrap();
        let source = MemSource::from_samples(&pcm, 1, 16, rate as usize);
        let stream =
            flacenc::encode_with_fixed_block_size(&config, source, config.block_size).unwrap();

        let mut info = ByteSink::new();
        stream.stream_info().write(&mut info).unwrap();
        let info = info.as_slice();

        let mut bytes = Vec::new();
        bytes.extend_from_slice(b"fLaC");
        bytes.push(u8::from(!with_comment) << 7);
        bytes.extend_from_slice(&u32::try_from(info.len()).unwrap().to_be_bytes()[1..]);
        bytes.extend_from_slice(info);
        if with_comment {
            // VORBIS_COMMENT, flagged last, with a vendor string and no items.
            let vendor = b"reference libFLAC";
            let len = 4 + vendor.len() + 4;
            bytes.push(0x80 | 4);
            bytes.extend_from_slice(&u32::try_from(len).unwrap().to_be_bytes()[1..]);
            bytes.extend_from_slice(&u32::try_from(vendor.len()).unwrap().to_le_bytes());
            bytes.extend_from_slice(vendor);
            bytes.extend_from_slice(&0u32.to_le_bytes());
        }
        for index in 0..stream.frame_count() {
            let frame = stream.frame(index).unwrap();
            let mut sink = ByteSink::new();
            frame.write(&mut sink).unwrap();
            bytes.extend_from_slice(sink.as_slice());
        }
        std::fs::write(path, bytes).unwrap();
    }

    /// One Ogg page carrying complete packets (the CRC is not verified on read).
    fn ogg_page(packets: &[&[u8]], header_type_flag: u8, sequence: u32) -> Vec<u8> {
        let mut segments = Vec::new();
        let mut content = Vec::new();
        for packet in packets {
            let mut remaining = packet.len();
            while remaining >= 255 {
                segments.push(255);
                remaining -= 255;
            }
            segments.push(remaining as u8);
            content.extend_from_slice(packet);
        }

        let mut out = Vec::new();
        out.extend_from_slice(b"OggS");
        out.push(0); // version
        out.push(header_type_flag);
        out.extend_from_slice(&0u64.to_le_bytes()); // granule position
        out.extend_from_slice(&1u32.to_le_bytes()); // serial
        out.extend_from_slice(&sequence.to_le_bytes());
        out.extend_from_slice(&0u32.to_le_bytes()); // checksum (not verified)
        out.push(u8::try_from(segments.len()).unwrap());
        out.extend_from_slice(&segments);
        out.extend_from_slice(&content);
        out
    }

    /// Minimal Ogg Vorbis carrier with one `RATING:<email>` comment.
    fn ogg_vorbis_with_rating(email: &str, value: &str) -> Vec<u8> {
        let mut ident = b"\x01vorbis".to_vec();
        ident.extend_from_slice(&0u32.to_le_bytes()); // version
        ident.push(2); // channels
        ident.extend_from_slice(&44_100u32.to_le_bytes());
        ident.extend_from_slice(&0i32.to_le_bytes()); // bitrate maximum
        ident.extend_from_slice(&128_000i32.to_le_bytes()); // nominal
        ident.extend_from_slice(&0i32.to_le_bytes()); // minimum
        ident.push(0xB8); // blocksize nibbles
        ident.push(1); // framing

        let vendor = b"mixar ogg fixture";
        let item = format!("RATING:{email}={value}");
        let mut comment = b"\x03vorbis".to_vec();
        comment.extend_from_slice(&u32::try_from(vendor.len()).unwrap().to_le_bytes());
        comment.extend_from_slice(vendor);
        comment.extend_from_slice(&1u32.to_le_bytes()); // one item
        comment.extend_from_slice(&u32::try_from(item.len()).unwrap().to_le_bytes());
        comment.extend_from_slice(item.as_bytes());

        // The first page must hold only the identification packet: lofty's
        // file-type guess looks for `vorbis` at byte 29.
        let mut ogg = ogg_page(&[&ident], 0x02, 0);
        ogg.extend_from_slice(&ogg_page(&[&comment, b"\x05vorbis"], 0, 1));
        ogg
    }

    fn temp_path(name: &str) -> (tempfile::TempDir, PathBuf) {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join(name);
        (dir, path)
    }

    #[test]
    fn id3v2_writes_the_whole_track_information_and_reads_back() {
        let (_dir, path) = temp_path("track.wav");
        write_minimal_wav(&path);

        let report = write_track_tags(&path, &full_patch()).unwrap();

        assert_eq!(report.container, Some(TagContainer::Id3v2));
        assert!(report.wrote());
        for field in TagField::ALL {
            assert_eq!(
                report.outcome(field),
                Some(FieldWrite::Written),
                "{field:?}"
            );
        }

        let tags = read_file_tags(&path).unwrap();
        assert_eq!(tags.title.as_deref(), Some("Night Drive"));
        assert_eq!(tags.artist.as_deref(), Some("Someone"));
        assert_eq!(tags.album.as_deref(), Some("Some Album"));
        assert_eq!(tags.genre.as_deref(), Some("House"));
        assert_eq!(tags.bpm, Some(128.0));
        assert_eq!(tags.key.as_deref(), Some("Am"));
        assert_eq!(tags.rating, Some(4), "POPM frames read back as four stars");
        assert_eq!(tags.comment.as_deref(), Some("Peak-time"));
        assert_eq!(tags.year, Some(2024));
        assert_eq!(tags.track_number, Some(3));
        assert_eq!(tags.disc_number, Some(1));
        assert_eq!(tags.color.as_deref(), Some("Pink"));
    }

    #[test]
    fn year_write_keeps_a_full_date() {
        let mut tag = Tag::new(TagType::VorbisComments);
        assert!(tag.insert_text(ItemKey::Year, "2024-05-01".to_string()));
        assert_eq!(apply_year(&mut tag, 2024), FieldWrite::Unchanged);
        assert_eq!(tag.get_string(ItemKey::Year), Some("2024-05-01"));

        assert_eq!(apply_year(&mut tag, 2025), FieldWrite::Written);
        assert_eq!(tag.get_string(ItemKey::Year), Some("2025"));

        // A longer stored year must not satisfy a shorter requested prefix.
        assert!(tag.insert_text(ItemKey::Year, "1999".to_string()));
        assert_eq!(apply_year(&mut tag, 199), FieldWrite::Written);
        assert_eq!(tag.get_string(ItemKey::Year), Some("199"));
    }

    #[test]
    fn year_write_keeps_a_matching_date_tag() {
        let mut tag = Tag::new(TagType::VorbisComments);
        assert!(tag.insert_text(ItemKey::RecordingDate, "2024-05-01".to_string()));
        assert_eq!(apply_year(&mut tag, 2024), FieldWrite::Unchanged);
        assert_eq!(tag.get_string(ItemKey::Year), None);
    }

    #[test]
    fn number_write_keeps_a_slash_total() {
        let mut tag = Tag::new(TagType::VorbisComments);
        assert!(tag.insert_text(ItemKey::TrackNumber, "3/12".to_string()));
        assert_eq!(
            apply_number(&mut tag, ItemKey::TrackNumber, 3),
            FieldWrite::Unchanged
        );
        assert_eq!(tag.get_string(ItemKey::TrackNumber), Some("3/12"));

        assert_eq!(
            apply_number(&mut tag, ItemKey::TrackNumber, 4),
            FieldWrite::Written
        );
        assert_eq!(tag.get_string(ItemKey::TrackNumber), Some("4"));
    }

    #[test]
    fn rating_round_trips_in_text_containers() {
        let mut tag = Tag::new(TagType::VorbisComments);
        assert_eq!(apply_rating(&mut tag, 4), FieldWrite::Written);
        assert_eq!(tag.get_string(ItemKey::Popularimeter), Some("0.8"));
        assert_eq!(apply_rating(&mut tag, 4), FieldWrite::Unchanged);
        assert_eq!(apply_rating(&mut tag, 0), FieldWrite::Absent);
        assert_eq!(apply_rating(&mut tag, 6), FieldWrite::Absent);

        let mut mp4 = Tag::new(TagType::Mp4Ilst);
        assert_eq!(apply_rating(&mut mp4, 4), FieldWrite::Written);
        let ilst: lofty::mp4::Ilst = mp4.into();
        let mut back: Tag = ilst.into();
        assert_eq!(
            back.get_string(ItemKey::Popularimeter),
            Some("|4|0"),
            "rate stays the star count"
        );
        assert_eq!(apply_rating(&mut back, 4), FieldWrite::Unchanged);

        let mut ape = Tag::new(TagType::Ape);
        assert_eq!(apply_rating(&mut ape, 4), FieldWrite::Unsupported);
        assert_eq!(ape.items().count(), 0, "no key written");
    }

    #[test]
    fn vorbis_rating_alias_with_a_plain_rating_keeps_one_value() {
        let mut tag = Tag::new(TagType::VorbisComments);
        assert!(tag.insert_text(ItemKey::Popularimeter, "0.2".to_string()));
        assert!(tag.push(TagItem::new(
            ItemKey::Popularimeter,
            ItemValue::Text("foo@example.com|4|0".into())
        )));

        collapse_vorbis_rating_aliases(&mut tag);

        // The alias (which the reader preferred) wins and stays parseable.
        assert_eq!(
            tag.get_strings(ItemKey::Popularimeter).collect::<Vec<_>>(),
            vec!["0.8"]
        );
    }

    #[test]
    fn vorbis_rating_alias_is_rewritten_as_a_plain_normalized_rating() {
        use lofty::ogg::tag::VorbisComments;
        use lofty::tag::TagExt;

        let (_dir, path) = temp_path("alias.flac");
        write_minimal_flac(&path, true);
        let mut comments = VorbisComments::new();
        comments.set_vendor("reference libFLAC".to_string());
        comments.insert("RATING:foo@example.com".to_string(), "100".to_string());
        comments
            .save_to_path(&path, WriteOptions::default())
            .expect("write suffixed rating");

        assert_eq!(read_file_tags(&path).unwrap().rating, Some(5));

        // A title-only patch still has to leave a rating other software parses.
        let report = write_track_tags(
            &path,
            &TrackTags {
                title: Some("Night Drive".into()),
                ..TrackTags::default()
            },
        )
        .unwrap();
        assert!(report.wrote());

        let tagged = Probe::open(&path).unwrap().read().unwrap();
        let tag = tagged.primary_tag().expect("vorbis comments");
        assert_eq!(tag.get_string(ItemKey::TrackTitle), Some("Night Drive"));
        assert_eq!(tag.get_string(ItemKey::Popularimeter), Some("1.0"));
        assert_eq!(read_file_tags(&path).unwrap().rating, Some(5));
    }

    #[test]
    fn ogg_vorbis_rating_alias_is_collapsed_by_the_generic_writer() {
        let (_dir, path) = temp_path("alias.ogg");
        std::fs::write(&path, ogg_vorbis_with_rating("foo@example.com", "100")).unwrap();
        assert_eq!(read_file_tags(&path).unwrap().rating, Some(5));

        // Ogg Vorbis/Opus/Speex go through the generic tag path, not the FLAC
        // typed path; the alias collapse must still run there.
        let report = write_track_tags(
            &path,
            &TrackTags {
                title: Some("Night Drive".into()),
                ..TrackTags::default()
            },
        )
        .unwrap();
        assert!(report.wrote());
        assert_eq!(
            report.container,
            Some(TagContainer::VorbisComments),
            "the generic Vorbis path handled this file"
        );

        let tagged = Probe::open(&path).unwrap().read().unwrap();
        let tag = tagged.primary_tag().expect("vorbis comments");
        assert_eq!(tag.get_string(ItemKey::TrackTitle), Some("Night Drive"));
        assert_eq!(
            tag.get_string(ItemKey::Popularimeter),
            Some("1.0"),
            "the alias is rewritten as a plain normalized rating"
        );
        assert_eq!(read_file_tags(&path).unwrap().rating, Some(5));
    }

    fn id3v2_title_tag(title: &str) -> Vec<u8> {
        fn syncsafe(len: usize) -> [u8; 4] {
            [
                ((len >> 21) & 0x7F) as u8,
                ((len >> 14) & 0x7F) as u8,
                ((len >> 7) & 0x7F) as u8,
                (len & 0x7F) as u8,
            ]
        }

        let mut data = vec![3u8]; // UTF-8
        data.extend_from_slice(title.as_bytes());
        let mut frame = b"TIT2".to_vec();
        frame.extend_from_slice(&syncsafe(data.len()));
        frame.extend_from_slice(&[0, 0]); // flags
        frame.extend_from_slice(&data);

        let mut tag = b"ID3\x04\x00\x00".to_vec();
        tag.extend_from_slice(&syncsafe(frame.len()));
        tag.extend_from_slice(&frame);
        tag
    }

    #[test]
    fn id3v2_prefixed_flac_is_still_writable() {
        let (_dir, path) = temp_path("prefixed.flac");
        write_minimal_flac(&path, true);
        let flac = std::fs::read(&path).unwrap();
        let mut prefixed = id3v2_title_tag("Old Title");
        prefixed.extend_from_slice(&flac);
        std::fs::write(&path, prefixed).unwrap();

        let report = write_track_tags(
            &path,
            &TrackTags {
                title: Some("Night Drive".into()),
                bpm: Some(127.98),
                ..TrackTags::default()
            },
        )
        .unwrap();
        assert!(report.wrote());

        let bytes = std::fs::read(&path).unwrap();
        assert_eq!(&bytes[..3], b"ID3", "the leading ID3v2 tag survives");
        assert!(
            bytes.windows(4).any(|window| window == b"fLaC"),
            "the FLAC stream marker is still present"
        );
        let tags = read_file_tags(&path).unwrap();
        assert_eq!(tags.title.as_deref(), Some("Night Drive"));
        assert_eq!(tags.bpm, Some(127.98));
    }

    #[test]
    fn vorbis_rating_write_compares_the_effective_rating() {
        // A plain rating matching the request must not hide a disagreeing
        // alias: the reader reports the alias, so the write must fix it.
        let mut tag = Tag::new(TagType::VorbisComments);
        assert!(tag.insert_text(ItemKey::Popularimeter, "0.8".to_string()));
        assert!(tag.push(TagItem::new(
            ItemKey::Popularimeter,
            ItemValue::Text("foo@example.com|1|0".into())
        )));
        assert_eq!(apply_rating(&mut tag, 4), FieldWrite::Written);
        assert_eq!(
            tag.get_strings(ItemKey::Popularimeter).collect::<Vec<_>>(),
            vec!["0.8"]
        );

        // An unchanged rating stays Unchanged, and a foreign scale that reads
        // as the same star keeps its own text.
        let mut plain = Tag::new(TagType::VorbisComments);
        assert!(plain.insert_text(ItemKey::Popularimeter, "0.8".to_string()));
        assert_eq!(apply_rating(&mut plain, 4), FieldWrite::Unchanged);

        let mut foreign = Tag::new(TagType::VorbisComments);
        assert!(foreign.insert_text(ItemKey::Popularimeter, "80".to_string()));
        assert_eq!(apply_rating(&mut foreign, 4), FieldWrite::Unchanged);
        assert_eq!(foreign.get_string(ItemKey::Popularimeter), Some("80"));
    }

    #[test]
    fn id3_popm_mirrors_every_writer_scale_and_keeps_foreign_frames() {
        let mut tag = Tag::new(TagType::Id3v2);
        // A Serato reader's own frame, plus a MusicBee frame with a play count
        // and an outdated rating.
        assert!(tag.push(TagItem::new(
            ItemKey::Popularimeter,
            ItemValue::Text("Serato|2|0".into())
        )));
        assert!(tag.push(TagItem::new(
            ItemKey::Popularimeter,
            ItemValue::Text("MusicBee|2|7".into())
        )));

        assert_eq!(apply_rating(&mut tag, 4), FieldWrite::Written);
        let texts: Vec<&str> = tag.get_strings(ItemKey::Popularimeter).collect();
        assert_eq!(
            texts,
            vec![
                "Serato|2|0",
                "traktor@native-instruments.de|4|0",
                "users@musicbrainz.org|4|0",
                "MusicBee|4|7",
                "Windows Media Player 9 Series|4|0",
            ],
            "foreign frames survive, mirrored frames are rewritten in order, \
             and the play counter is kept"
        );
        assert_eq!(apply_rating(&mut tag, 4), FieldWrite::Unchanged);
        assert_eq!(apply_rating(&mut tag, 5), FieldWrite::Written);
        assert_eq!(tag.get_strings(ItemKey::Popularimeter).count(), 5);
    }

    #[test]
    fn id3_popm_frames_carry_the_writer_specific_byte_scales() {
        let (_dir, path) = temp_path("track.wav");
        write_minimal_wav(&path);

        let report = write_track_tags(
            &path,
            &TrackTags {
                rating: Some(4),
                ..TrackTags::default()
            },
        )
        .unwrap();
        assert_eq!(report.outcome(TagField::Rating), Some(FieldWrite::Written));

        // Picard's frame goes through lofty's provider (51-step: 204); every
        // other mirrored frame ends on the stepped 1/64/128/196/255 set.
        assert_eq!(popm_byte(&path, "users@musicbrainz.org"), 204);
        assert_eq!(popm_byte(&path, "traktor@native-instruments.de"), 196);
        assert_eq!(popm_byte(&path, "MusicBee"), 196);
        assert_eq!(popm_byte(&path, "Windows Media Player 9 Series"), 196);

        let before = std::fs::read(&path).unwrap();
        let report = write_track_tags(
            &path,
            &TrackTags {
                rating: Some(4),
                ..TrackTags::default()
            },
        )
        .unwrap();
        assert_eq!(
            report.outcome(TagField::Rating),
            Some(FieldWrite::Unchanged)
        );
        assert!(!report.wrote());
        assert_eq!(std::fs::read(&path).unwrap(), before);
    }

    #[test]
    fn foreign_popm_bytes_survive_a_write() {
        let (_dir, path) = temp_path("rated.wav");
        write_wav_with_popm(
            &path,
            &[
                ("Serato", 196),
                ("no.1@mediamonkey.com", 64),
                // A foreign 51-scale writer: its byte is re-encoded on the
                // stepped set, but the star it stands for is unchanged.
                ("other@example.com", 153),
            ],
        );
        assert_eq!(read_file_tags(&path).unwrap().rating, Some(4));

        let report = write_track_tags(
            &path,
            &TrackTags {
                title: Some("Night Drive".into()),
                ..TrackTags::default()
            },
        )
        .unwrap();
        assert!(report.wrote());

        // Stepped writers keep their exact byte across the save.
        assert_eq!(popm_byte(&path, "Serato"), 196);
        assert_eq!(popm_byte(&path, "no.1@mediamonkey.com"), 64);
        // The 51-scale frame moves onto the stepped set, star intact.
        assert_eq!(popm_byte(&path, "other@example.com"), 128);
        assert_eq!(read_file_tags(&path).unwrap().rating, Some(4));
    }

    #[test]
    fn foreign_popm_frames_read_on_each_writers_own_scale() {
        // Each writer's own canonical byte maps to the star it wrote.
        for (email, byte, expected) in [
            ("traktor@native-instruments.de", 51, 1),
            ("traktor@native-instruments.de", 153, 3),
            ("users@musicbrainz.org", 204, 4),
            ("MusicBee", 64, 2),
            ("Windows Media Player 9 Series", 196, 4),
            ("Serato", 128, 3),
            ("Serato", 1, 1),
            // Unknown emails (and an empty one) use the linear 51 scale.
            ("other@example.com", 204, 4),
            ("", 64, 2),
        ] {
            let (_dir, path) = temp_path("rated.wav");
            write_wav_with_popm(&path, &[(email, byte)]);
            assert_eq!(
                read_file_tags(&path).unwrap().rating,
                Some(expected),
                "{email:?} byte {byte}"
            );
        }

        // Several frames disagree: the mirrored writers outrank a foreign one.
        let (_dir, path) = temp_path("rated.wav");
        write_wav_with_popm(
            &path,
            &[
                ("Serato", 196),
                ("MusicBee", 64),
                ("Traktor@Native-Instruments.de", 153),
            ],
        );
        assert_eq!(read_file_tags(&path).unwrap().rating, Some(3));
    }

    /// `(last, block type)` for each FLAC metadata block, in file order.
    fn flac_metadata_blocks(path: &Path) -> Vec<(bool, u8)> {
        let bytes = std::fs::read(path).unwrap();
        assert_eq!(&bytes[..4], b"fLaC", "FLAC stream marker");
        let mut blocks = Vec::new();
        let mut pos = 4;
        loop {
            let header = bytes[pos];
            let len =
                u32::from_be_bytes([0, bytes[pos + 1], bytes[pos + 2], bytes[pos + 3]]) as usize;
            let last = header & 0x80 != 0;
            blocks.push((last, header & 0x7f));
            pos += 4 + len;
            if last {
                break;
            }
        }
        blocks
    }

    /// A WAV carrying exactly the given `POPM` frames (`email`, raw rating
    /// byte) in a hand-built ID3v2.4 `id3 ` chunk, so foreign writers' bytes can
    /// be injected without going through Mixar's own writer.
    fn write_wav_with_popm(path: &Path, frames: &[(&str, u8)]) {
        fn syncsafe(value: u32) -> [u8; 4] {
            let mut out = [0u8; 4];
            for (index, byte) in out.iter_mut().enumerate() {
                *byte = ((value >> (7 * (3 - index))) & 0x7f) as u8;
            }
            out
        }

        let mut tag = Vec::new();
        tag.extend_from_slice(b"ID3\x04\x00\x00");
        tag.extend_from_slice(&[0; 4]); // size, patched below
        for (email, rating) in frames {
            let mut payload = Vec::new();
            payload.extend_from_slice(email.as_bytes());
            payload.push(0);
            payload.push(*rating);
            payload.extend_from_slice(&0u32.to_be_bytes());
            tag.extend_from_slice(b"POPM");
            tag.extend_from_slice(&syncsafe(u32::try_from(payload.len()).unwrap()));
            tag.extend_from_slice(&[0, 0]); // frame flags
            tag.extend_from_slice(&payload);
        }
        let id3_len = u32::try_from(tag.len()).unwrap();
        tag[6..10].copy_from_slice(&syncsafe(id3_len - 10));

        let sample_rate = 8_000u32;
        let pcm = vec![0u8; sample_rate as usize * 2];
        let data_size = u32::try_from(pcm.len()).unwrap();
        let id3_pad = id3_len % 2; // RIFF chunks are word-aligned
        let riff_len = 4 + (8 + 16) + (8 + id3_len + id3_pad) + (8 + data_size);

        let mut file = std::fs::File::create(path).unwrap();
        file.write_all(b"RIFF").unwrap();
        file.write_all(&riff_len.to_le_bytes()).unwrap();
        file.write_all(b"WAVEfmt ").unwrap();
        file.write_all(&16u32.to_le_bytes()).unwrap();
        file.write_all(&1u16.to_le_bytes()).unwrap();
        file.write_all(&1u16.to_le_bytes()).unwrap();
        file.write_all(&sample_rate.to_le_bytes()).unwrap();
        file.write_all(&(sample_rate * 2).to_le_bytes()).unwrap();
        file.write_all(&2u16.to_le_bytes()).unwrap();
        file.write_all(&16u16.to_le_bytes()).unwrap();
        file.write_all(b"id3 ").unwrap();
        file.write_all(&id3_len.to_le_bytes()).unwrap();
        file.write_all(&tag).unwrap();
        if id3_pad == 1 {
            file.write_all(&[0]).unwrap();
        }
        file.write_all(b"data").unwrap();
        file.write_all(&data_size.to_le_bytes()).unwrap();
        file.write_all(&pcm).unwrap();
    }

    /// The rating byte of the `POPM` frame carrying `email` in `path`.
    fn popm_byte(path: &Path, email: &str) -> u8 {
        let bytes = std::fs::read(path).unwrap();
        let needle = format!("{email}\0");
        let start = bytes
            .windows(needle.len())
            .position(|window| window == needle.as_bytes())
            .unwrap_or_else(|| panic!("no POPM frame for {email}"));
        bytes[start + needle.len()]
    }

    #[test]
    fn id3v2_rounds_fractional_bpm_and_is_idempotent() {
        let (_dir, path) = temp_path("track.wav");
        write_minimal_wav(&path);

        let report = write_track_tags(
            &path,
            &TrackTags {
                bpm: Some(127.98),
                ..TrackTags::default()
            },
        )
        .unwrap();
        assert_eq!(
            report.outcome(TagField::Bpm),
            Some(FieldWrite::Rounded { stored: 128 })
        );
        assert_eq!(read_file_tags(&path).unwrap().bpm, Some(128.0));

        // A second pass with the same value must not rewrite the file.
        let before = std::fs::read(&path).unwrap();
        let report = write_track_tags(
            &path,
            &TrackTags {
                bpm: Some(127.98),
                ..TrackTags::default()
            },
        )
        .unwrap();
        assert_eq!(report.outcome(TagField::Bpm), Some(FieldWrite::Unchanged));
        assert!(!report.wrote());
        assert_eq!(std::fs::read(&path).unwrap(), before);
    }

    #[test]
    fn vorbis_comments_keep_fractional_bpm_and_are_idempotent() {
        let (_dir, path) = temp_path("track.flac");
        write_minimal_flac(&path, true);

        let patch = TrackTags {
            bpm: Some(127.98),
            key: Some("F#m".into()),
            title: Some("Night Drive".into()),
            rating: Some(4),
            comment: Some("Peak time".into()),
            year: Some(2024),
            track_number: Some(3),
            disc_number: Some(2),
            color: Some("Aqua".into()),
            ..TrackTags::default()
        };
        let report = write_track_tags(&path, &patch).unwrap();

        assert_eq!(report.container, Some(TagContainer::VorbisComments));
        assert_eq!(report.outcome(TagField::Bpm), Some(FieldWrite::Written));
        assert_eq!(report.outcome(TagField::Key), Some(FieldWrite::Written));
        assert_eq!(report.outcome(TagField::Title), Some(FieldWrite::Written));

        let tags = read_file_tags(&path).unwrap();
        assert_eq!(tags.bpm, Some(127.98));
        assert_eq!(tags.key.as_deref(), Some("F#m"));
        assert_eq!(tags.title.as_deref(), Some("Night Drive"));
        assert_eq!(tags.rating, Some(4));
        assert_eq!(tags.comment.as_deref(), Some("Peak time"));
        assert_eq!(tags.year, Some(2024));
        assert_eq!(tags.track_number, Some(3));
        assert_eq!(tags.disc_number, Some(2));
        assert_eq!(tags.color.as_deref(), Some("Aqua"));

        let before = std::fs::read(&path).unwrap();
        let report = write_track_tags(&path, &patch).unwrap();
        assert!(!report.wrote());
        for field in [
            TagField::Bpm,
            TagField::Key,
            TagField::Title,
            TagField::Rating,
            TagField::Comment,
            TagField::Year,
            TagField::TrackNumber,
            TagField::DiscNumber,
            TagField::Color,
        ] {
            assert_eq!(
                report.outcome(field),
                Some(FieldWrite::Unchanged),
                "{field:?}"
            );
        }
        assert_eq!(std::fs::read(&path).unwrap(), before);
    }

    #[test]
    fn flac_whose_only_block_is_streaminfo_gets_a_comment_block() {
        let (_dir, path) = temp_path("stripped.flac");
        write_minimal_flac(&path, false);

        let report = write_track_tags(&path, &full_patch()).unwrap();

        assert_eq!(report.container, Some(TagContainer::VorbisComments));
        assert!(report.wrote());
        for field in TagField::ALL {
            assert_eq!(
                report.outcome(field),
                Some(FieldWrite::Written),
                "{field:?}"
            );
        }
        // A comment block appended after a STREAMINFO still flagged last is read
        // as audio, so the metadata chain has to stay well-formed: STREAMINFO
        // not last, a VORBIS_COMMENT block, and exactly one last-block flag.
        let blocks = flac_metadata_blocks(&path);
        assert_eq!(blocks.first(), Some(&(false, 0_u8)), "STREAMINFO not last");
        assert!(
            blocks.iter().any(|(_, kind)| *kind == 4),
            "expected a VORBIS_COMMENT block, got {blocks:?}"
        );
        assert_eq!(
            blocks.iter().filter(|(last, _)| *last).count(),
            1,
            "exactly one block is flagged last: {blocks:?}"
        );
        assert_eq!(blocks.last().map(|(last, _)| *last), Some(true));
        let tags = read_file_tags(&path).unwrap();
        assert_eq!(tags.title.as_deref(), Some("Night Drive"));
        assert_eq!(tags.rating, Some(4));

        let before = std::fs::read(&path).unwrap();
        let report = write_track_tags(&path, &full_patch()).unwrap();
        assert!(!report.wrote());
        assert_eq!(std::fs::read(&path).unwrap(), before);
    }

    #[test]
    fn mp4_ilst_maps_track_information_to_its_atoms() {
        let mut tag = Tag::new(TagType::Mp4Ilst);
        for (key, value) in [
            (ItemKey::TrackTitle, "Night Drive"),
            (ItemKey::TrackArtist, "Someone"),
            (ItemKey::AlbumTitle, "Some Album"),
            (ItemKey::Genre, "House"),
            (ItemKey::InitialKey, "Am"),
            (ItemKey::Comment, "Peak time"),
            (ItemKey::Color, "Pink"),
        ] {
            assert_eq!(apply_text(&mut tag, key, value), FieldWrite::Written);
        }
        assert_eq!(apply_bpm(&mut tag, 127.98), FieldWrite::Written);
        assert_eq!(apply_rating(&mut tag, 4), FieldWrite::Written);
        assert_eq!(apply_year(&mut tag, 2024), FieldWrite::Written);
        assert_eq!(
            apply_number(&mut tag, ItemKey::TrackNumber, 3),
            FieldWrite::Written
        );
        assert_eq!(
            apply_number(&mut tag, ItemKey::DiscNumber, 1),
            FieldWrite::Written
        );

        // Round-trip through the MP4 atom mapping proves the fields land on the
        // atoms TagLib/Mixxx read — including the freeform BPM and initialkey
        // names rather than the integer `tmpo` atom.
        let ilst: lofty::mp4::Ilst = tag.into();
        let back: Tag = ilst.into();
        assert_eq!(back.get_string(ItemKey::TrackTitle), Some("Night Drive"));
        assert_eq!(back.get_string(ItemKey::TrackArtist), Some("Someone"));
        assert_eq!(back.get_string(ItemKey::AlbumTitle), Some("Some Album"));
        assert_eq!(back.get_string(ItemKey::Genre), Some("House"));
        assert_eq!(back.get_string(ItemKey::Bpm), Some("127.98"));
        assert_eq!(back.get_string(ItemKey::InitialKey), Some("Am"));
        assert_eq!(back.get_string(ItemKey::IntegerBpm), None);
        // lofty round-trips popularimeters as `email|stars|counter`; the empty
        // email is what keeps MP4's email-less `rate` atom at the star count.
        assert_eq!(back.get_string(ItemKey::Popularimeter), Some("|4|0"));
        assert_eq!(back.get_string(ItemKey::Comment), Some("Peak time"));
        assert_eq!(back.get_string(ItemKey::RecordingDate), Some("2024"));
        assert_eq!(back.get_string(ItemKey::TrackNumber), Some("3"));
        assert_eq!(back.get_string(ItemKey::DiscNumber), Some("1"));
        assert_eq!(back.get_string(ItemKey::Color), Some("Pink"));
    }

    #[test]
    fn ape_writes_text_fields_but_has_no_bpm_or_key() {
        let mut tag = Tag::new(TagType::Ape);
        assert_eq!(
            apply_text(&mut tag, ItemKey::TrackTitle, "Night Drive"),
            FieldWrite::Written
        );
        assert_eq!(
            apply_text(&mut tag, ItemKey::Genre, "House"),
            FieldWrite::Written
        );
        assert_eq!(apply_bpm(&mut tag, 128.0), FieldWrite::Unsupported);
        assert_eq!(
            apply_text(&mut tag, ItemKey::InitialKey, "Am"),
            FieldWrite::Unsupported
        );
        for (key, value) in [(ItemKey::Comment, "Peak time"), (ItemKey::Color, "Pink")] {
            assert_eq!(apply_text(&mut tag, key, value), FieldWrite::Written);
        }
        // APE's key map has no rating entry.
        assert_eq!(apply_rating(&mut tag, 4), FieldWrite::Unsupported);
        assert_eq!(apply_year(&mut tag, 2024), FieldWrite::Written);
        assert_eq!(
            apply_number(&mut tag, ItemKey::TrackNumber, 3),
            FieldWrite::Written
        );
        assert_eq!(tag.items().count(), 6);
    }

    #[test]
    fn unrequested_fields_are_not_reported() {
        let (_dir, path) = temp_path("track.wav");
        write_minimal_wav(&path);

        let report = write_track_tags(
            &path,
            &TrackTags {
                genre: Some("House".into()),
                ..TrackTags::default()
            },
        )
        .unwrap();
        assert_eq!(report.fields, vec![(TagField::Genre, FieldWrite::Written)]);
        assert_eq!(report.outcome(TagField::Title), None);
    }

    #[test]
    fn ignores_unusable_values() {
        let mut tag = Tag::new(TagType::VorbisComments);
        assert_eq!(
            apply_text(&mut tag, ItemKey::TrackTitle, "   "),
            FieldWrite::Absent
        );
        assert_eq!(apply_bpm(&mut tag, f64::NAN), FieldWrite::Absent);
        assert_eq!(apply_bpm(&mut tag, -4.0), FieldWrite::Absent);
        assert_eq!(tag.items().count(), 0);

        // A blank request is reported as Absent rather than silently dropped.
        let (_dir, path) = temp_path("track.wav");
        write_minimal_wav(&path);
        let report = write_track_tags(
            &path,
            &TrackTags {
                title: Some(String::new()),
                bpm: Some(f64::NAN),
                ..TrackTags::default()
            },
        )
        .unwrap();
        assert_eq!(report.outcome(TagField::Title), Some(FieldWrite::Absent));
        assert_eq!(report.outcome(TagField::Bpm), Some(FieldWrite::Absent));
        assert!(!report.wrote());
    }

    #[test]
    fn stem_containers_are_never_rewritten() {
        let report = write_track_tags(Path::new("/music/Track.stem.mp4"), &full_patch()).unwrap();
        assert_eq!(report.container, None);
        assert!(!report.wrote());
        for field in TagField::ALL {
            assert_eq!(
                report.outcome(field),
                Some(FieldWrite::Refused),
                "{field:?}"
            );
        }
    }

    #[test]
    fn default_tags_report_nothing_to_write() {
        let (_dir, path) = temp_path("track.wav");
        write_minimal_wav(&path);
        let before = std::fs::read(&path).unwrap();

        let patch = TrackTags::default();
        assert!(patch.is_empty());
        let report = write_track_tags(&path, &patch).unwrap();
        assert!(report.fields.is_empty());
        assert!(!report.wrote());
        assert_eq!(std::fs::read(&path).unwrap(), before);
    }

    #[test]
    fn non_audio_file_errors() {
        let (_dir, path) = temp_path("notes.txt");
        std::fs::write(&path, b"not audio").unwrap();
        let err = write_track_tags(
            &path,
            &TrackTags {
                bpm: Some(128.0),
                ..TrackTags::default()
            },
        )
        .unwrap_err();
        let message = err.to_string();
        assert!(message.contains("open") || message.contains("read tags"));
    }

    #[test]
    fn untouched_frame_multiplicity_is_compared() {
        fn frame(kind: SeratoFrameKind, payload: &[u8]) -> SeratoFrame {
            SeratoFrame {
                kind,
                status: crate::serato::FrameStatus::Valid,
                payload: payload.to_vec(),
                stored: None,
            }
        }

        let plan = SeratoWritePlan::default();
        let before = SeratoPayload {
            frames: vec![
                frame(SeratoFrameKind::BeatGrid, b"grid"),
                frame(SeratoFrameKind::BeatGrid, b"grid"),
            ],
            ..Default::default()
        };
        let dropped = SeratoPayload {
            frames: vec![frame(SeratoFrameKind::BeatGrid, b"grid")],
            ..Default::default()
        };
        assert_eq!(
            unpreserved_frame_kind(&before, &dropped, &plan),
            Some(SeratoFrameKind::BeatGrid),
            "one surviving carrier cannot satisfy two identical untouched frames"
        );
        assert_eq!(
            unpreserved_frame_kind(&before, &before.clone(), &plan),
            None
        );
    }

    #[test]
    fn untouched_frames_compare_decoded_payloads() {
        fn frame(
            kind: SeratoFrameKind,
            status: crate::serato::FrameStatus,
            payload: &[u8],
            stored: Option<&[u8]>,
        ) -> SeratoFrame {
            SeratoFrame {
                kind,
                status,
                payload: payload.to_vec(),
                stored: stored.map(<[u8]>::to_vec),
            }
        }

        let plan = SeratoWritePlan::default();
        let before = SeratoPayload {
            frames: vec![frame(
                SeratoFrameKind::Markers2,
                crate::serato::FrameStatus::Valid,
                b"payload",
                Some(b"payload\0"),
            )],
            ..Default::default()
        };
        let reenveloped = SeratoPayload {
            frames: vec![frame(
                SeratoFrameKind::Markers2,
                crate::serato::FrameStatus::Valid,
                b"payload",
                Some(b"payload"),
            )],
            ..Default::default()
        };
        assert_eq!(
            unpreserved_frame_kind(&before, &reenveloped, &plan),
            None,
            "a tag library may re-envelope a carrier without changing its payload"
        );

        let invalid_before = SeratoPayload {
            frames: vec![frame(
                SeratoFrameKind::Markers2,
                crate::serato::FrameStatus::Invalid,
                b"",
                Some(b"\xFF"),
            )],
            ..Default::default()
        };
        let invalid_after = SeratoPayload {
            frames: vec![frame(
                SeratoFrameKind::Markers2,
                crate::serato::FrameStatus::Invalid,
                b"",
                Some(b"\xFE"),
            )],
            ..Default::default()
        };
        assert_eq!(
            unpreserved_frame_kind(&invalid_before, &invalid_after, &plan),
            Some(SeratoFrameKind::Markers2),
            "undecodable frames are still compared byte-for-byte"
        );
    }

    #[test]
    fn container_mapping_matches_written_types() {
        assert_eq!(TagContainer::of(TagType::Id3v2), Some(TagContainer::Id3v2));
        assert_eq!(
            TagContainer::of(TagType::VorbisComments),
            Some(TagContainer::VorbisComments)
        );
        assert_eq!(
            TagContainer::of(TagType::Mp4Ilst),
            Some(TagContainer::Mp4Ilst)
        );
        assert_eq!(TagContainer::of(TagType::Ape), Some(TagContainer::Ape));
        assert_eq!(TagContainer::of(TagType::Id3v1), None);
        assert_eq!(TagContainer::of(TagType::RiffInfo), None);
        assert_eq!(TagContainer::of(TagType::AiffText), None);
    }
}
