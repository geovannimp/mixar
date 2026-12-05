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
//! The carriers are walked byte-for-byte rather than through a tag library:
//! Serato values are opaque bytes, and a tag library's UTF-8 rules would drop a
//! non-UTF-8 value entirely, losing the very bytes write-back must preserve. A
//! damaged value still produces an invalid frame with its raw bytes in
//! [`RawGeoBFrame::stored`] and marks the scan incomplete.

use std::fs::File;
use std::io::{self, Read, Seek, SeekFrom};
use std::path::Path;

use base64::engine::general_purpose::STANDARD;
use base64::Engine as _;

use super::id3::{RawGeoBFrame, TagScan};
use super::{
    markers2, SeratoContainer, SeratoFrameKind, SERATO_BEATGRID_ATOM, SERATO_MARKERS_ATOM,
    SERATO_MARKERS_V2_ATOM,
};

/// Shared prefix of every stored Serato value.
const VALUE_PREFIX: &[u8] = b"application/octet-stream\0\0";
/// Freeform mean (`----:com.serato.dj:*`) that carries Serato data in MP4.
const MP4_MEAN: &[u8] = super::SERATO_DJ_MEAN.as_bytes();
/// Largest carrier block read into memory (Vorbis comment or freeform atom).
const MAX_CARRIER_BYTES: u64 = 16 * 1024 * 1024;
/// Hard cap on Vorbis-comment items inspected in one block.
const MAX_VORBIS_ITEMS: usize = 65_536;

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
/// The handle may be at any position; this seeks to the bytes it needs and
/// leaves it after the parsed metadata. Structural failures mark the scan
/// incomplete instead of returning an error.
pub(crate) fn scan_reader(file: &mut File, container: SeratoContainer) -> anyhow::Result<TagScan> {
    match container {
        SeratoContainer::Flac => scan_flac(file, 0),
        SeratoContainer::Mp4 => scan_mp4(file),
        _ => unreachable!("only FLAC and MP4 are dispatched here"),
    }
}

/// Offset of the `fLaC` marker when `file` starts with an ID3v2 tag that is
/// immediately followed by FLAC metadata. `None` for a plain MP3 or a damaged
/// prefix, which keep the ID3 path.
pub(crate) fn id3v2_flac_offset(file: &mut File) -> anyhow::Result<Option<u64>> {
    let mut header = [0u8; 10];
    if !read_at(file, 0, &mut header)? || &header[..3] != b"ID3" {
        return Ok(None);
    }
    let Some(size) = syncsafe_u32(&header[6..10]) else {
        return Ok(None);
    };
    // ID3v2.4 may put a 10-byte footer after the declared size.
    let after_tag = 10u64 + u64::from(size);
    for offset in [after_tag, after_tag.saturating_add(10)] {
        let mut marker = [0u8; 4];
        if read_at(file, offset, &mut marker)? && &marker == b"fLaC" {
            return Ok(Some(offset));
        }
    }
    Ok(None)
}

// ---------------------------------------------------------------------------
// FLAC Vorbis comments
// ---------------------------------------------------------------------------

pub(crate) fn scan_flac(file: &mut File, marker: u64) -> anyhow::Result<TagScan> {
    let file_len = file.metadata()?.len();
    let mut pos = marker.saturating_add(4); // after `fLaC`
    let mut frames = Vec::new();
    let mut complete = true;

    loop {
        let Some(header_end) = pos.checked_add(4) else {
            complete = false;
            break;
        };
        if header_end > file_len {
            complete = false;
            break;
        }
        let mut header = [0u8; 4];
        if !read_at(file, pos, &mut header)? {
            complete = false;
            break;
        }
        let last = header[0] & 0x80 != 0;
        let block_type = header[0] & 0x7F;
        let block_len = u32::from_be_bytes([0, header[1], header[2], header[3]]) as u64;
        let Some(block_end) = header_end.checked_add(block_len) else {
            complete = false;
            break;
        };
        if block_end > file_len {
            complete = false;
            break;
        }

        if block_type == 4 {
            if block_len > MAX_CARRIER_BYTES {
                complete = false;
            } else {
                let mut block = vec![0u8; block_len as usize];
                if !read_at(file, header_end, &mut block)? {
                    complete = false;
                    break;
                }
                let parsed = vorbis_values(&block);
                if !parsed.complete {
                    complete = false;
                }
                for (key, value) in parsed.items {
                    if let Some((kind, field)) = flac_field(&key) {
                        frames.push(frame(kind, field, &value, &mut complete));
                    }
                }
            }
        }

        pos = block_end;
        if last {
            break;
        }
    }

    Ok(TagScan {
        container: Some(SeratoContainer::Flac),
        frames,
        scan_complete: complete,
    })
}

struct VorbisValues {
    items: Vec<(Vec<u8>, Vec<u8>)>,
    complete: bool,
}

/// Read the raw `KEY=value` items of one VORBIS_COMMENT block.
///
/// Keys and values stay bytes: a value does not need to be UTF-8 here, and
/// base64 decoding operates on bytes.
fn vorbis_values(block: &[u8]) -> VorbisValues {
    let mut parsed = VorbisValues {
        items: Vec::new(),
        complete: true,
    };
    let mut pos = 0usize;
    let Some(vendor_len) = read_le_u32(block, &mut pos) else {
        parsed.complete = false;
        return parsed;
    };
    let Some(after_vendor) = pos
        .checked_add(vendor_len)
        .filter(|end| *end <= block.len())
    else {
        parsed.complete = false;
        return parsed;
    };
    pos = after_vendor;
    let Some(count) = read_le_u32(block, &mut pos) else {
        parsed.complete = false;
        return parsed;
    };
    if count > MAX_VORBIS_ITEMS {
        parsed.complete = false;
    }

    for _ in 0..count.min(MAX_VORBIS_ITEMS) {
        let Some(item_len) = read_le_u32(block, &mut pos) else {
            parsed.complete = false;
            break;
        };
        let Some(item_end) = pos.checked_add(item_len).filter(|end| *end <= block.len()) else {
            parsed.complete = false;
            break;
        };
        let item = &block[pos..item_end];
        pos = item_end;
        let Some(equals) = item.iter().position(|byte| *byte == b'=') else {
            parsed.complete = false;
            continue;
        };
        parsed
            .items
            .push((item[..equals].to_vec(), item[equals + 1..].to_vec()));
    }

    // Trailing bytes after the declared items mean this block was not fully
    // understood; a later rewrite could otherwise drop them silently.
    if pos != block.len() {
        parsed.complete = false;
    }

    parsed
}

fn read_le_u32(data: &[u8], pos: &mut usize) -> Option<usize> {
    let bytes = data.get(*pos..*pos + 4)?;
    *pos += 4;
    Some(u32::from_le_bytes([bytes[0], bytes[1], bytes[2], bytes[3]]) as usize)
}

fn flac_field(key: &[u8]) -> Option<(SeratoFrameKind, &'static str)> {
    if key.eq_ignore_ascii_case(b"SERATO_MARKERS_V2") {
        Some((SeratoFrameKind::Markers2, "Serato Markers2"))
    } else if key.eq_ignore_ascii_case(b"SERATO_BEATGRID") {
        Some((SeratoFrameKind::BeatGrid, "Serato BeatGrid"))
    } else {
        None
    }
}

// ---------------------------------------------------------------------------
// MP4 freeform atoms
// ---------------------------------------------------------------------------

fn scan_mp4(file: &mut File) -> anyhow::Result<TagScan> {
    let file_len = file.metadata()?.len();
    let (moov_start, moov_end) = match find_region_strict(file, 0, file_len, b"moov")? {
        Region::Found { start, end } => (start, end),
        // A file with `ftyp` but no readable `moov` is structurally damaged.
        Region::Absent | Region::Malformed => {
            return Ok(incomplete(SeratoContainer::Mp4));
        }
    };
    let (udta_start, udta_end) = match find_region_strict(file, moov_start, moov_end, b"udta")? {
        Region::Found { start, end } => (start, end),
        Region::Absent => return Ok(empty(SeratoContainer::Mp4)),
        Region::Malformed => return Ok(incomplete(SeratoContainer::Mp4)),
    };
    let (meta_start, meta_end) = match find_region_strict(file, udta_start, udta_end, b"meta")? {
        Region::Found { start, end } => (start, end),
        Region::Absent => return Ok(empty(SeratoContainer::Mp4)),
        Region::Malformed => return Ok(incomplete(SeratoContainer::Mp4)),
    };
    // `meta` is normally a full atom with a four-byte version/flags prefix, but
    // some encoders write it as a plain container.
    let meta_start = if looks_like_atom(file, meta_start, meta_end)? {
        meta_start
    } else {
        meta_start.saturating_add(4)
    };
    let (ilst_start, ilst_end) = match find_region_strict(file, meta_start, meta_end, b"ilst")? {
        Region::Found { start, end } => (start, end),
        Region::Absent => return Ok(empty(SeratoContainer::Mp4)),
        Region::Malformed => return Ok(incomplete(SeratoContainer::Mp4)),
    };

    let mut frames = Vec::new();
    let mut complete = true;
    let mut pos = ilst_start;
    while pos < ilst_end {
        let Some(atom) = read_atom_header(file, pos, ilst_end)? else {
            complete = false;
            break;
        };
        pos = atom.atom_end;
        if &atom.id != b"----" {
            continue;
        }
        if atom.body_len > MAX_CARRIER_BYTES {
            complete = false;
            continue;
        }
        let mut body = vec![0u8; atom.body_len as usize];
        if !read_at(file, atom.body_start, &mut body)? {
            complete = false;
            break;
        }
        let parsed = parse_freeform(&body);
        if !parsed.complete {
            complete = false;
        }
        let Some(mean) = parsed.mean else {
            continue;
        };
        if mean != MP4_MEAN {
            continue;
        }
        let Some(name) = parsed.name else {
            // A `com.serato.dj` freeform without a readable name cannot be
            // attributed, but it still makes the scan untrustworthy.
            complete = false;
            continue;
        };
        let Some((kind, field)) = mp4_field(&name) else {
            continue;
        };
        if parsed.data_atoms.is_empty() {
            complete = false;
            frames.push(RawGeoBFrame {
                kind,
                payload: Vec::new(),
                stored: Some(Vec::new()),
            });
            continue;
        }
        for (data_type, value) in parsed.data_atoms {
            if data_type != 1 {
                // Present but not stored as UTF-8: retain the raw payload and
                // mark it invalid rather than skipping the atom silently.
                complete = false;
                frames.push(RawGeoBFrame {
                    kind,
                    payload: Vec::new(),
                    stored: Some(value),
                });
            } else {
                frames.push(frame(kind, field, &value, &mut complete));
            }
        }
    }

    Ok(TagScan {
        container: Some(SeratoContainer::Mp4),
        frames,
        scan_complete: complete,
    })
}

struct Freeform {
    mean: Option<Vec<u8>>,
    name: Option<Vec<u8>>,
    /// `(data type code, payload after the eight-byte type/locale prefix)`.
    data_atoms: Vec<(u32, Vec<u8>)>,
    complete: bool,
}

fn parse_freeform(body: &[u8]) -> Freeform {
    let mut parsed = Freeform {
        mean: None,
        name: None,
        data_atoms: Vec::new(),
        complete: true,
    };
    let mut pos = 0usize;
    while pos < body.len() {
        let Some((id, payload, next)) = slice_atom(body, pos) else {
            parsed.complete = false;
            break;
        };
        pos = next;
        match &id {
            b"mean" | b"name" => {
                let Some(text) = payload.get(4..) else {
                    parsed.complete = false;
                    continue;
                };
                if &id == b"mean" {
                    if parsed.mean.is_none() {
                        parsed.mean = Some(text.to_vec());
                    }
                } else if parsed.name.is_none() {
                    parsed.name = Some(text.to_vec());
                }
            }
            b"data" => {
                if payload.len() < 8 {
                    parsed.complete = false;
                    continue;
                }
                let data_type =
                    u32::from_be_bytes([payload[0], payload[1], payload[2], payload[3]]);
                parsed.data_atoms.push((data_type, payload[8..].to_vec()));
            }
            _ => {}
        }
    }
    parsed
}

fn slice_atom(data: &[u8], pos: usize) -> Option<([u8; 4], &[u8], usize)> {
    let header = data.get(pos..pos + 8)?;
    let size = u32::from_be_bytes([header[0], header[1], header[2], header[3]]) as usize;
    if size < 8 {
        return None;
    }
    let end = pos.checked_add(size)?;
    let body = data.get(pos + 8..end)?;
    Some(([header[4], header[5], header[6], header[7]], body, end))
}

fn mp4_field(name: &[u8]) -> Option<(SeratoFrameKind, &'static str)> {
    if name == SERATO_MARKERS_V2_ATOM.as_bytes() {
        Some((SeratoFrameKind::Markers2, "Serato Markers2"))
    } else if name == SERATO_MARKERS_ATOM.as_bytes() {
        Some((SeratoFrameKind::MarkersLegacy, "Serato Markers_"))
    } else if name == SERATO_BEATGRID_ATOM.as_bytes() {
        Some((SeratoFrameKind::BeatGrid, "Serato BeatGrid"))
    } else {
        None
    }
}

/// Raw values of Serato carriers this writer does not own, in a stable order.
///
/// Recognized frames are compared through their decoded payloads by the
/// write-back verification. These are the fields it must not touch: unknown
/// `SERATO_*` Vorbis items and unknown `com.serato.dj` freeform atoms. They are
/// read from the bytes, not through a tag library, so a value lofty would drop
/// is still compared.
pub(crate) fn foreign_serato_values(path: &Path) -> anyhow::Result<Vec<(Vec<u8>, Vec<u8>)>> {
    let bytes = std::fs::read(path)?;
    let mut values = if bytes.get(..4) == Some(b"fLaC")
        || (bytes.get(..3) == Some(b"ID3") && flac_marker_offset(&bytes).is_ok())
    {
        foreign_flac_values(&bytes)?
    } else if bytes.get(4..8) == Some(b"ftyp") {
        foreign_mp4_values(&bytes)?
    } else {
        Vec::new()
    };
    values.sort();
    Ok(values)
}

fn foreign_flac_values(bytes: &[u8]) -> anyhow::Result<Vec<(Vec<u8>, Vec<u8>)>> {
    let (_, blocks, _) = split_flac(bytes)?;
    let mut values = Vec::new();
    for (block_type, body) in blocks {
        if block_type != 4 {
            continue;
        }
        let Ok((_, items)) = parse_comment_body(&body) else {
            continue;
        };
        for (key, value) in items {
            if flac_field(&key).is_none() && is_serato_key(&key) {
                values.push((key, value));
            }
        }
    }
    Ok(values)
}

fn is_serato_key(key: &[u8]) -> bool {
    key.get(..7)
        .is_some_and(|prefix| prefix.eq_ignore_ascii_case(b"SERATO_"))
}

fn foreign_mp4_values(bytes: &[u8]) -> anyhow::Result<Vec<(Vec<u8>, Vec<u8>)>> {
    let Some(moov) = child_atom(bytes, b"moov") else {
        return Ok(Vec::new());
    };
    let Some(udta) = child_atom(moov, b"udta") else {
        return Ok(Vec::new());
    };
    let Some(meta) = child_atom(udta, b"meta") else {
        return Ok(Vec::new());
    };
    // `meta` is normally a full atom with a four-byte version/flags prefix, but
    // some encoders write it as a plain container.
    let meta = if child_atom(meta, b"ilst").is_some() {
        meta
    } else {
        meta.get(4..).unwrap_or(&[])
    };
    let Some(ilst) = child_atom(meta, b"ilst") else {
        return Ok(Vec::new());
    };

    let mut values = Vec::new();
    let mut pos = 0usize;
    while let Some((id, body, next)) = slice_atom(ilst, pos) {
        pos = next;
        if &id != b"----" {
            continue;
        }
        let parsed = parse_freeform(body);
        let (Some(mean), Some(name)) = (parsed.mean, parsed.name) else {
            continue;
        };
        if mean != MP4_MEAN || mp4_field(&name).is_some() {
            continue;
        }
        for (_, value) in parsed.data_atoms {
            values.push((name.clone(), value));
        }
    }
    Ok(values)
}

fn child_atom<'a>(body: &'a [u8], wanted: &[u8; 4]) -> Option<&'a [u8]> {
    let mut pos = 0usize;
    while let Some((id, payload, next)) = slice_atom(body, pos) {
        if &id == wanted {
            return Some(payload);
        }
        pos = next;
    }
    None
}

// ---------------------------------------------------------------------------
// Shared decoding
// ---------------------------------------------------------------------------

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
/// base64 padding-chop quirk for *stored carrier values*: the trailing character
/// is the chopped remainder and must be dropped. (The Markers2 logical payload
/// uses the opposite repair in [`markers2::decode_base64`], which appends an
/// `A`.) Dropping it here before calling `decode_base64` means that function's
/// `1 mod 4` branch never fires, so the two quirks are not double-corrected. A
/// value that does not decode to the *expected* field name is malformed; a
/// wrong field name can never stand in for another field.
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

/// The envelope field name a recognized frame is stored under.
fn envelope_field(kind: SeratoFrameKind) -> Option<&'static str> {
    match kind {
        SeratoFrameKind::Markers2 => Some("Serato Markers2"),
        SeratoFrameKind::MarkersLegacy => Some("Serato Markers_"),
        SeratoFrameKind::BeatGrid => Some("Serato BeatGrid"),
        SeratoFrameKind::MikCuePoints | SeratoFrameKind::MikKey => None,
    }
}

/// Base64 of the shared envelope, padding chopped, optionally wrapped at 72
/// characters with a linefeed between groups (Serato's own layout).
fn encode_stored(field: &str, payload: &[u8], wrap: bool) -> String {
    let mut envelope = VALUE_PREFIX.to_vec();
    envelope.extend_from_slice(field.as_bytes());
    envelope.push(0);
    envelope.extend_from_slice(payload);
    let mut text = STANDARD.encode(&envelope);
    while text.ends_with('=') {
        text.pop();
    }
    if !wrap {
        return text;
    }

    let bytes = text.into_bytes();
    let mut out = Vec::with_capacity(bytes.len() + bytes.len() / 72);
    for (index, chunk) in bytes.chunks(72).enumerate() {
        if index > 0 {
            out.push(b'\n');
        }
        out.extend_from_slice(chunk);
    }
    String::from_utf8(out).expect("base64 is ASCII")
}

/// The FLAC Vorbis key and stored value for a recognized frame.
pub(crate) fn flac_stored_value(
    kind: SeratoFrameKind,
    payload: &[u8],
) -> Option<(&'static str, String)> {
    let key = match kind {
        SeratoFrameKind::Markers2 => "SERATO_MARKERS_V2",
        SeratoFrameKind::BeatGrid => "SERATO_BEATGRID",
        _ => return None,
    };
    let field = envelope_field(kind)?;
    Some((key, encode_stored(field, payload, true)))
}

/// The MP4 `com.serato.dj` freeform name and stored value for a recognized
/// frame. `markers`/`markersv2` wrap at 72 characters; `beatgrid` does not.
pub(crate) fn mp4_stored_value(
    kind: SeratoFrameKind,
    payload: &[u8],
) -> Option<(&'static str, String)> {
    let (name, wrap) = match kind {
        SeratoFrameKind::Markers2 => (SERATO_MARKERS_V2_ATOM, true),
        SeratoFrameKind::MarkersLegacy => (SERATO_MARKERS_ATOM, true),
        SeratoFrameKind::BeatGrid => (SERATO_BEATGRID_ATOM, false),
        _ => return None,
    };
    let field = envelope_field(kind)?;
    Some((name, encode_stored(field, payload, wrap)))
}

/// Raw Vorbis-comment items whose value is not valid UTF-8. Lofty drops these
/// while reading FLAC, so write-back has to restore them from the original
/// bytes after the tag library has done its work.
pub(crate) fn flac_malformed_items(path: &Path) -> anyhow::Result<Vec<(Vec<u8>, Vec<u8>)>> {
    let bytes = std::fs::read(path)?;
    let Some((_, items)) = parse_flac_comment(&bytes)? else {
        return Ok(Vec::new());
    };
    Ok(items
        .into_iter()
        .filter(|(_, value)| std::str::from_utf8(value).is_err())
        .collect())
}

/// Re-insert any raw FLAC items that lofty dropped, then rewrite the metadata
/// chain. Only items passed in (the malformed ones) are added.
pub(crate) fn restore_flac_malformed_items(
    path: &Path,
    wanted: &[(Vec<u8>, Vec<u8>)],
) -> anyhow::Result<()> {
    if wanted.is_empty() {
        return Ok(());
    }
    let bytes = std::fs::read(path)?;
    let (prefix, mut blocks, audio) = split_flac(&bytes)?;
    let Some(comment_index) = blocks.iter().position(|(kind, _)| *kind == 4) else {
        anyhow::bail!("staged FLAC lost its Vorbis-comment block");
    };
    let (vendor, mut items) = parse_comment_body(&blocks[comment_index].1)?;

    let mut present: std::collections::BTreeMap<CommentItem, usize> =
        std::collections::BTreeMap::new();
    for item in &items {
        *present.entry(item.clone()).or_default() += 1;
    }
    let mut wanted_counts: std::collections::BTreeMap<CommentItem, usize> =
        std::collections::BTreeMap::new();
    for item in wanted {
        *wanted_counts.entry(item.clone()).or_default() += 1;
    }

    let mut changed = false;
    for (item, count) in wanted_counts {
        let missing = count.saturating_sub(present.get(&item).copied().unwrap_or(0));
        for _ in 0..missing {
            items.push(item.clone());
            changed = true;
        }
    }
    if !changed {
        return Ok(());
    }
    blocks[comment_index].1 = encode_comment_body(&vendor, &items);
    blocks = blocks
        .into_iter()
        .enumerate()
        .filter(|(index, (kind, _))| *kind != 4 || *index == comment_index)
        .map(|(_, block)| block)
        .collect();

    let mut out = Vec::new();
    out.extend_from_slice(prefix);
    out.extend_from_slice(b"fLaC");
    let last = blocks.len() - 1;
    for (index, (kind, body)) in blocks.iter().enumerate() {
        out.push(if index == last { 0x80 } else { 0 } | kind);
        let len = u32::try_from(body.len())?;
        out.extend_from_slice(&len.to_be_bytes()[1..]);
        out.extend_from_slice(body);
    }
    out.extend_from_slice(audio);
    std::fs::write(path, out)?;
    Ok(())
}

/// Check that the malformed items this write had to preserve are still present,
/// including how many times each exact `(key, value)` pair occurs.
pub(crate) fn verify_flac_malformed_items(
    path: &Path,
    wanted: &[(Vec<u8>, Vec<u8>)],
) -> anyhow::Result<()> {
    let present = flac_malformed_items(path)?;
    let mut present_counts: std::collections::BTreeMap<CommentItem, usize> =
        std::collections::BTreeMap::new();
    for item in &present {
        *present_counts.entry(item.clone()).or_default() += 1;
    }
    let mut wanted_counts: std::collections::BTreeMap<CommentItem, usize> =
        std::collections::BTreeMap::new();
    for item in wanted {
        *wanted_counts.entry(item.clone()).or_default() += 1;
    }
    for (item, count) in wanted_counts {
        anyhow::ensure!(
            present_counts.get(&item).copied().unwrap_or(0) >= count,
            "staged FLAC lost a malformed Serato comment"
        );
    }
    Ok(())
}

type CommentItem = (Vec<u8>, Vec<u8>);
type CommentBody = (Vec<u8>, Vec<CommentItem>);
type MetadataBlock = (u8, Vec<u8>);

/// Bytes before `fLaC` (a leading ID3v2 tag), the metadata blocks `(type, body)`
/// and the audio bytes after the chain.
fn split_flac(bytes: &[u8]) -> anyhow::Result<(&[u8], Vec<MetadataBlock>, &[u8])> {
    let marker = flac_marker_offset(bytes)?;
    let prefix = &bytes[..marker];
    let mut pos = marker + 4;
    let mut blocks = Vec::new();
    loop {
        let Some(header) = bytes.get(pos..pos + 4) else {
            anyhow::bail!("staged FLAC metadata is truncated");
        };
        let header = u32::from_be_bytes([header[0], header[1], header[2], header[3]]);
        let len = (header & 0x00FF_FFFF) as usize;
        let start = pos + 4;
        let end = start
            .checked_add(len)
            .filter(|end| *end <= bytes.len())
            .ok_or_else(|| anyhow::anyhow!("staged FLAC metadata is truncated"))?;
        blocks.push((((header >> 24) & 0x7F) as u8, bytes[start..end].to_vec()));
        pos = end;
        if header & 0x8000_0000 != 0 {
            break;
        }
    }
    Ok((prefix, blocks, &bytes[pos..]))
}

/// Offset of `fLaC`, tolerating a leading ID3v2 tag (which FLAC files may carry
/// and lofty re-emits before the stream marker).
fn flac_marker_offset(bytes: &[u8]) -> anyhow::Result<usize> {
    if bytes.get(..4) == Some(b"fLaC") {
        return Ok(0);
    }
    if bytes.get(..3) == Some(b"ID3") {
        if let Some(size) = bytes.get(6..10).and_then(syncsafe_u32) {
            let after_tag = 10 + size as usize;
            // ID3v2.4 may put a 10-byte footer after the declared size.
            for offset in [after_tag, after_tag.saturating_add(10)] {
                if bytes.get(offset..offset + 4) == Some(b"fLaC") {
                    return Ok(offset);
                }
            }
        }
    }
    anyhow::bail!("staged FLAC has no stream marker")
}

fn syncsafe_u32(bytes: &[u8]) -> Option<u32> {
    if bytes.len() != 4 || bytes.iter().any(|byte| byte & 0x80 != 0) {
        return None;
    }
    Some(
        (u32::from(bytes[0]) << 21)
            | (u32::from(bytes[1]) << 14)
            | (u32::from(bytes[2]) << 7)
            | u32::from(bytes[3]),
    )
}

fn parse_flac_comment(bytes: &[u8]) -> anyhow::Result<Option<CommentBody>> {
    let (_, blocks, _) = split_flac(bytes)?;
    blocks
        .into_iter()
        .find(|(kind, _)| *kind == 4)
        .map(|(_, body)| parse_comment_body(&body))
        .transpose()
}

fn parse_comment_body(body: &[u8]) -> anyhow::Result<CommentBody> {
    let mut pos = 0usize;
    let vendor_len = read_le_u32(body, &mut pos)
        .ok_or_else(|| anyhow::anyhow!("FLAC vendor length is truncated"))?;
    let vendor = body
        .get(pos..pos + vendor_len)
        .ok_or_else(|| anyhow::anyhow!("FLAC vendor is truncated"))?
        .to_vec();
    pos += vendor_len;
    let count = read_le_u32(body, &mut pos)
        .ok_or_else(|| anyhow::anyhow!("FLAC comment count is truncated"))?;
    let mut items = Vec::new();
    for _ in 0..count {
        let len = read_le_u32(body, &mut pos)
            .ok_or_else(|| anyhow::anyhow!("FLAC comment length is truncated"))?;
        let item = body
            .get(pos..pos + len)
            .ok_or_else(|| anyhow::anyhow!("FLAC comment is truncated"))?;
        pos += len;
        let Some(equals) = item.iter().position(|byte| *byte == b'=') else {
            continue;
        };
        items.push((item[..equals].to_vec(), item[equals + 1..].to_vec()));
    }
    Ok((vendor, items))
}

fn encode_comment_body(vendor: &[u8], items: &[(Vec<u8>, Vec<u8>)]) -> Vec<u8> {
    let mut body = Vec::new();
    body.extend_from_slice(&(vendor.len() as u32).to_le_bytes());
    body.extend_from_slice(vendor);
    body.extend_from_slice(&(items.len() as u32).to_le_bytes());
    for (key, value) in items {
        let len = key.len() + 1 + value.len();
        body.extend_from_slice(&(len as u32).to_le_bytes());
        body.extend_from_slice(key);
        body.push(b'=');
        body.extend_from_slice(value);
    }
    body
}

fn empty(container: SeratoContainer) -> TagScan {
    TagScan {
        container: Some(container),
        frames: Vec::new(),
        scan_complete: true,
    }
}

fn incomplete(container: SeratoContainer) -> TagScan {
    TagScan {
        container: Some(container),
        frames: Vec::new(),
        scan_complete: false,
    }
}

// ---------------------------------------------------------------------------
// Bounded file access
// ---------------------------------------------------------------------------

/// Result of looking for one atom inside a byte range.
enum Region {
    Found { start: u64, end: u64 },
    Absent,
    Malformed,
}

fn find_region_strict(
    file: &mut File,
    start: u64,
    end: u64,
    wanted: &[u8; 4],
) -> anyhow::Result<Region> {
    let mut pos = start;
    while pos < end {
        let Some(atom) = read_atom_header(file, pos, end)? else {
            return Ok(Region::Malformed);
        };
        if &atom.id == wanted {
            return Ok(Region::Found {
                start: atom.body_start,
                end: atom.atom_end,
            });
        }
        pos = atom.atom_end;
    }
    Ok(Region::Absent)
}

struct AtomHeader {
    id: [u8; 4],
    body_start: u64,
    body_len: u64,
    atom_end: u64,
}

fn read_atom_header(file: &mut File, pos: u64, end: u64) -> anyhow::Result<Option<AtomHeader>> {
    let Some(header_end) = pos.checked_add(8) else {
        return Ok(None);
    };
    if header_end > end {
        return Ok(None);
    }
    let mut header = [0u8; 8];
    if !read_at(file, pos, &mut header)? {
        return Ok(None);
    }
    let id = [header[4], header[5], header[6], header[7]];
    let mut size = u32::from_be_bytes([header[0], header[1], header[2], header[3]]) as u64;
    let mut header_len = 8u64;
    if size == 1 {
        let Some(extended_end) = pos.checked_add(16) else {
            return Ok(None);
        };
        if extended_end > end {
            return Ok(None);
        }
        let mut extended = [0u8; 8];
        if !read_at(file, pos + 8, &mut extended)? {
            return Ok(None);
        }
        size = u64::from_be_bytes(extended);
        header_len = 16;
    } else if size == 0 {
        // The atom extends to the end of its parent.
        size = end - pos;
    }
    if size < header_len {
        return Ok(None);
    }
    let Some(atom_end) = pos.checked_add(size) else {
        return Ok(None);
    };
    if atom_end > end {
        return Ok(None);
    }
    Ok(Some(AtomHeader {
        id,
        body_start: pos + header_len,
        body_len: size - header_len,
        atom_end,
    }))
}

/// Whether `start` looks like an atom header that fits in `[start, end)`.
///
/// Used only to tell a full `meta` atom (four version/flags bytes first) from
/// the non-standard plain-container form.
fn looks_like_atom(file: &mut File, start: u64, end: u64) -> anyhow::Result<bool> {
    let Some(header_end) = start.checked_add(8) else {
        return Ok(false);
    };
    if header_end > end {
        return Ok(false);
    }
    let mut header = [0u8; 8];
    if !read_at(file, start, &mut header)? {
        return Ok(false);
    }
    let size = u32::from_be_bytes([header[0], header[1], header[2], header[3]]) as u64;
    if size < 8 {
        return Ok(false);
    }
    let id = &header[4..8];
    if !id
        .iter()
        .all(|byte| byte.is_ascii_graphic() || *byte == b' ')
    {
        return Ok(false);
    }
    Ok(start
        .checked_add(size)
        .is_some_and(|atom_end| atom_end <= end))
}

fn read_at(file: &mut File, offset: u64, buf: &mut [u8]) -> io::Result<bool> {
    file.seek(SeekFrom::Start(offset))?;
    let mut filled = 0usize;
    while filled < buf.len() {
        match file.read(&mut buf[filled..]) {
            Ok(0) => return Ok(false),
            Ok(read) => filled += read,
            Err(error) if error.kind() == io::ErrorKind::Interrupted => continue,
            Err(error) => return Err(error),
        }
    }
    Ok(true)
}
