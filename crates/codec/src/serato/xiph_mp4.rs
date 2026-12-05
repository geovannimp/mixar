//! FLAC Vorbis-comment and MP4 freeform-atom carriers for Serato frames.
//!
//! FLAC stores the same logical payload as the ID3 GEOB frames as the value of
//! `SERATO_MARKERS_V2` and `SERATO_BEATGRID`. MP4 stores it in `com.serato.dj`
//! freeform atoms named `markersv2`, `markers` and `beatgrid`. Both wrap the
//! payload in an `application/octet-stream\0\0<field name>\0` envelope and
//! base64-encode it, optionally with a linefeed every 72 characters.
//!
//! `markers` uses a 19-byte entry layout on MP4 instead of ID3's 22 bytes; that
//! is decoded by [`super::markers_legacy::parse_mp4`].
//!
//! Only Lofty is used to reach the carrier values; no Lofty type escapes the
//! crate. A malformed value keeps its original bytes in the frame, marks the
//! scan incomplete and yields an invalid frame instead of failing the read.

use std::fs::File;
use std::io::{Seek, SeekFrom};

use lofty::config::ParseOptions;
use lofty::file::AudioFile;
use lofty::flac::FlacFile;
use lofty::mp4::{AtomData, AtomIdent, Mp4File};

use super::id3::{RawGeoBFrame, TagScan};
use super::{markers2, SeratoContainer, SeratoFrameKind};

/// Shared prefix of every stored Serato value.
const VALUE_PREFIX: &[u8] = b"application/octet-stream\0\0";
/// Freeform mean (`----:com.serato.dj:*`) that carries Serato data in MP4.
const MP4_MEAN: &str = "com.serato.dj";

/// Container recognized from the first bytes of a file, if this module reads it.
pub(crate) fn container_from_head(head: &[u8]) -> Option<SeratoContainer> {
    if head.len() >= 4 && &head[..4] == b"fLaC" {
        Some(SeratoContainer::Flac)
    } else if head.len() >= 8 && &head[4..8] == b"ftyp" {
        Some(SeratoContainer::Mp4)
    } else {
        None
    }
}

/// Scan a FLAC or MP4 file for Serato carrier values.
///
/// The handle may be at any position; this seeks back to the start and leaves it
/// after the parsed metadata. Structural parse failures mark the scan
/// incomplete instead of returning an error.
pub(crate) fn scan_reader(file: &mut File, container: SeratoContainer) -> anyhow::Result<TagScan> {
    file.seek(SeekFrom::Start(0))?;
    // Properties and artwork are irrelevant here and reading them rejects
    // minimal carriers that are still valid tag containers (and would decode
    // cover art on every library scan).
    let options = ParseOptions::new()
        .read_properties(false)
        .read_cover_art(false);
    match container {
        SeratoContainer::Flac => Ok(scan_flac(file, options)?),
        SeratoContainer::Mp4 => Ok(scan_mp4(file, options)?),
        _ => unreachable!("only FLAC and MP4 are dispatched here"),
    }
}

fn scan_flac(file: &mut File, options: ParseOptions) -> anyhow::Result<TagScan> {
    let Ok(flac) = FlacFile::read_from(file, options) else {
        return Ok(incomplete(SeratoContainer::Flac));
    };
    let mut frames = Vec::new();
    let mut complete = true;
    if let Some(comments) = flac.vorbis_comments() {
        for (key, value) in comments.items() {
            let Some((kind, field)) = flac_field(key) else {
                continue;
            };
            frames.push(frame(kind, field, value.as_bytes(), &mut complete));
        }
    }
    Ok(TagScan {
        container: Some(SeratoContainer::Flac),
        frames,
        scan_complete: complete,
    })
}

fn scan_mp4(file: &mut File, options: ParseOptions) -> anyhow::Result<TagScan> {
    let Ok(mp4) = Mp4File::read_from(file, options) else {
        return Ok(incomplete(SeratoContainer::Mp4));
    };
    let mut frames = Vec::new();
    let mut complete = true;
    if let Some(ilst) = mp4.ilst() {
        for atom in ilst {
            let AtomIdent::Freeform { mean, name } = atom.ident() else {
                continue;
            };
            if mean.as_ref() != MP4_MEAN {
                continue;
            }
            let Some((kind, field)) = mp4_field(name.as_ref()) else {
                continue;
            };
            for data in atom.data() {
                let Some(value) = atom_data_bytes(data) else {
                    continue;
                };
                frames.push(frame(kind, field, value, &mut complete));
            }
        }
    }
    Ok(TagScan {
        container: Some(SeratoContainer::Mp4),
        frames,
        scan_complete: complete,
    })
}

fn incomplete(container: SeratoContainer) -> TagScan {
    TagScan {
        container: Some(container),
        frames: Vec::new(),
        scan_complete: false,
    }
}

/// Decode one stored value, keeping the raw value whatever the outcome.
fn frame(kind: SeratoFrameKind, field: &str, stored: &[u8], complete: &mut bool) -> RawGeoBFrame {
    let payload = decode_field(stored, field);
    if payload.is_none() {
        *complete = false;
    }
    RawGeoBFrame {
        kind,
        payload: payload.unwrap_or_default(),
        stored: Some(stored.to_vec()),
    }
}

/// Base64-decode a stored value and unwrap its field envelope.
///
/// Whitespace and trailing NULs are ignored. A length of `1 mod 4` is Serato's
/// base64 padding-chop quirk, so the trailing character is dropped before the
/// normal decode. A value that does not decode to the *expected* field name is
/// malformed; a wrong field name can never stand in for another field.
fn decode_field(stored: &[u8], field: &str) -> Option<Vec<u8>> {
    let mut text: Vec<u8> = stored
        .iter()
        .copied()
        .filter(|byte| !byte.is_ascii_whitespace())
        .collect();
    while text.last() == Some(&0) {
        text.pop();
    }
    if text.is_empty() {
        return None;
    }
    if text.len() % 4 == 1 {
        text.pop();
    }
    let decoded = markers2::decode_base64(&text)?;
    let rest = decoded.strip_prefix(VALUE_PREFIX)?;
    let end = rest.iter().position(|byte| *byte == 0)?;
    if &rest[..end] != field.as_bytes() {
        return None;
    }
    Some(rest[end + 1..].to_vec())
}

fn flac_field(key: &str) -> Option<(SeratoFrameKind, &'static str)> {
    if key.eq_ignore_ascii_case("SERATO_MARKERS_V2") {
        Some((SeratoFrameKind::Markers2, "Serato Markers2"))
    } else if key.eq_ignore_ascii_case("SERATO_BEATGRID") {
        Some((SeratoFrameKind::BeatGrid, "Serato BeatGrid"))
    } else {
        None
    }
}

fn mp4_field(name: &str) -> Option<(SeratoFrameKind, &'static str)> {
    match name {
        "markersv2" => Some((SeratoFrameKind::Markers2, "Serato Markers2")),
        "markers" => Some((SeratoFrameKind::MarkersLegacy, "Serato Markers_")),
        "beatgrid" => Some((SeratoFrameKind::BeatGrid, "Serato BeatGrid")),
        _ => None,
    }
}

/// Freeform values are normally UTF-8; retain binary data too so a malformed
/// value is still surfaced as invalid rather than silently dropped.
fn atom_data_bytes(data: &AtomData) -> Option<&[u8]> {
    match data {
        AtomData::UTF8(text) | AtomData::UTF16(text) => Some(text.as_bytes()),
        AtomData::Unknown { data, .. } => Some(data),
        _ => None,
    }
}
