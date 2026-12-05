//! Write-side patching of the raw Serato GEOB payloads.
//!
//! The reader keeps each recognized frame's logical payload
//! ([`SeratoPayload::frames`]); this module patches those payloads in place
//! instead of re-serializing the aggregated, provenance-free cues/loops the
//! reader also exposes. Everything the writer does not own — `BPMLOCK`, `FLIP`,
//! unknown Markers2 records, reserved/lock bytes, the legacy footer and any
//! padding — is copied through byte-for-byte.
//!
//! The rules the reader established are kept here:
//!
//! - a descriptor that is absent is never authored, so a written kind must be
//!   adopted and its frame must still exist;
//! - Markers2 and the legacy descriptor are patched together from one snapshot,
//!   because the reader lets a set legacy entry override the Markers2 position
//!   of the same slot — leaving the legacy copy stale would restore a deleted
//!   cue on the next read;
//! - cue slots 8–15 are DB-only, legacy loop slot 8 is legacy-only, and a
//!   Markers2 `COLOR` record is the only track-colour authority written here.
//!
//! Nothing in this module touches the file system or Lofty; it turns one
//! [`SeratoPayload`] plus one [`SeratoWriteSnapshot`] into the exact logical
//! payloads that must replace the owned frames.

use base64::engine::general_purpose::STANDARD;
use base64::Engine as _;

use super::markers2::decode_base64;
use super::{
    SeratoContainer, SeratoCue, SeratoFrameKind, SeratoGridMarker, SeratoLoop, SeratoPayload,
    SeratoWriteGrid, SeratoWriteKind, SeratoWriteSnapshot,
};
use crate::tag_write::FieldWrite;

/// Markers2 cue/loop slots.
const MARKERS2_SLOTS: u8 = 8;
/// Legacy cue entries (slots 0–4).
const LEGACY_CUE_SLOTS: u8 = 5;
/// Legacy loop entries (slots 0–8).
const LEGACY_LOOP_SLOTS: u8 = 9;
/// Bytes per legacy entry.
const LEGACY_ENTRY_LEN: usize = 22;
/// Legacy header (magic + count) plus entries plus footer.
const LEGACY_TOTAL_LEN: usize = 6 + 14 * LEGACY_ENTRY_LEN + 4;
/// Bytes per MP4 `markers` entry.
const MP4_LEGACY_ENTRY_LEN: usize = 19;
/// MP4 legacy header (magic + count) plus entries plus footer.
const MP4_LEGACY_TOTAL_LEN: usize = 6 + 14 * MP4_LEGACY_ENTRY_LEN + 4;
/// `0xFFFFFFFF` marks an unset MP4 legacy position.
const MP4_LEGACY_UNSET: u32 = u32::MAX;
/// MP4 legacy entry type byte for an unset cue.
const MP4_LEGACY_CUE_UNSET: u8 = 0;
/// MP4 legacy entry type byte for a set cue.
const MP4_LEGACY_CUE_SET: u8 = 1;
/// MP4 legacy entry type byte for a saved loop, set or unset.
const MP4_LEGACY_LOOP: u8 = 3;
/// Legacy "value is set" flag byte.
const LEGACY_SET: u8 = 0x00;
/// Legacy "value is unset" flag byte and position sentinel.
const LEGACY_UNSET: u8 = 0x7F;
/// ARGB the community reference uses for a loop without its own colour.
const DEFAULT_LOOP_ARGB: u32 = 0x0027_AAE1;
/// Largest value a `serato32` three-byte position can carry.
const SERATO32_MAX: u32 = 0x00FF_FFFF;

/// One frame whose logical payload must be replaced.
#[derive(Debug, Clone, PartialEq, Eq)]
pub(crate) struct FramePatch {
    /// Which recognized frame this replaces (unique after the duplicate check).
    pub(crate) kind: SeratoFrameKind,
    /// Replacement logical payload, exactly as `SeratoFrame::payload`.
    pub(crate) payload: Vec<u8>,
}

/// What one write request would do to the file's Serato frames.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub(crate) struct SeratoWritePlan {
    /// Replacement payloads, in [`SeratoFrameKind`] order.
    pub(crate) patches: Vec<FramePatch>,
    /// Outcome per requested kind, in [`SeratoWriteKind::ALL`] order.
    pub(crate) outcomes: Vec<(SeratoWriteKind, FieldWrite)>,
}

impl SeratoWritePlan {
    /// Whether any owned frame changes.
    pub(crate) fn wrote(&self) -> bool {
        !self.patches.is_empty()
    }

    /// Outcome for one requested kind.
    #[cfg_attr(not(test), allow(dead_code))]
    pub(crate) fn outcome(&self, kind: SeratoWriteKind) -> Option<FieldWrite> {
        self.outcomes
            .iter()
            .find(|(candidate, _)| *candidate == kind)
            .map(|(_, outcome)| *outcome)
    }
}

/// Plan the frame patches for `snapshot`.
///
/// `Err` means the shape is genuinely unsafe: an owned descriptor is
/// duplicated or unreadable, or one owned record is structurally unusable. A
/// missing (or non-adopted) descriptor is not an error, and neither is an
/// incomplete scan: both report [`FieldWrite::Refused`] per kind, which is how
/// "never author a frame" survives without blocking ordinary tag writes.
pub(crate) fn plan(
    payload: &SeratoPayload,
    snapshot: &SeratoWriteSnapshot,
) -> anyhow::Result<SeratoWritePlan> {
    let mut plan = SeratoWritePlan::default();
    let requested = requested_kinds(snapshot);
    if requested.is_empty() {
        return Ok(plan);
    }

    if payload.container.is_none() {
        // The reader does not understand this container, so it cannot rewrite
        // its vendor frames; ordinary tag writes are unaffected.
        plan.outcomes = requested
            .into_iter()
            .map(|kind| (kind, FieldWrite::Unsupported))
            .collect();
        return Ok(plan);
    }
    if !payload.scan_complete {
        // An incomplete scan cannot prove which frames exist, so none may be
        // authored or patched. The ordinary fields still have a trustworthy
        // tag, and the vendor frames keep their decoded contents.
        plan.outcomes = requested
            .into_iter()
            .map(|kind| (kind, FieldWrite::Refused))
            .collect();
        return Ok(plan);
    }

    let need_cues = snapshot.cues.is_some();
    let need_loops = snapshot.loops.is_some();
    let need_colour = snapshot.colour.is_some();
    let need_grid = snapshot.grid.is_some();
    let need_markers = need_cues || need_loops || need_colour;

    let markers2 = owned_frame(payload, SeratoFrameKind::Markers2, need_markers)?;
    let legacy = owned_frame(
        payload,
        SeratoFrameKind::MarkersLegacy,
        need_cues || need_loops,
    )?;
    let grid = owned_frame(payload, SeratoFrameKind::BeatGrid, need_grid)?;

    let mut cues_changed = false;
    let mut loops_changed = false;
    let mut colour_changed = false;
    let mut colour_refused = false;
    let mut cues_refused = false;

    if need_markers {
        if let Some(frame) = markers2 {
            let edits = patch_markers2(&frame.payload, snapshot)?;
            if let Some(bytes) = edits.payload {
                plan.patches.push(FramePatch {
                    kind: SeratoFrameKind::Markers2,
                    payload: bytes,
                });
            }
            cues_changed |= edits.cues;
            loops_changed |= edits.loops;
            colour_changed |= edits.colour;
            colour_refused |= edits.colour_refused;
        }
    }
    if need_cues || need_loops {
        if let Some(frame) = legacy {
            let edits = patch_legacy(
                &frame.payload,
                snapshot,
                payload.container,
                markers2.is_some(),
            )?;
            if let Some(bytes) = edits.payload {
                plan.patches.push(FramePatch {
                    kind: SeratoFrameKind::MarkersLegacy,
                    payload: bytes,
                });
            }
            cues_changed |= edits.cues;
            loops_changed |= edits.loops;
            cues_refused |= edits.cues_refused;
        }
    }

    let mut grid_changed = false;
    if need_grid {
        if let Some(frame) = grid {
            let wanted = snapshot.grid.as_ref().expect("requested");
            if let Some(bytes) = patch_grid(&frame.payload, wanted)? {
                plan.patches.push(FramePatch {
                    kind: SeratoFrameKind::BeatGrid,
                    payload: bytes,
                });
                grid_changed = true;
            }
        }
    }

    for kind in requested {
        let outcome = match kind {
            SeratoWriteKind::Cues => {
                if cues_refused {
                    FieldWrite::Refused
                } else {
                    kind_outcome(
                        need_cues,
                        markers2.is_some() || legacy.is_some(),
                        cues_changed,
                    )
                }
            }
            SeratoWriteKind::Loops => kind_outcome(
                need_loops,
                markers2.is_some() || legacy.is_some(),
                loops_changed,
            ),
            SeratoWriteKind::Grid => kind_outcome(need_grid, grid.is_some(), grid_changed),
            SeratoWriteKind::Colour => {
                if need_colour && markers2.is_some() && colour_refused {
                    FieldWrite::Refused
                } else {
                    kind_outcome(need_colour, markers2.is_some(), colour_changed)
                }
            }
        };
        plan.outcomes.push((kind, outcome));
    }
    Ok(plan)
}

/// Report for one kind: no descriptor → `Refused` (never authored), changed →
/// `Written`, otherwise `Unchanged`.
fn kind_outcome(requested: bool, descriptor_present: bool, changed: bool) -> FieldWrite {
    if !requested || !descriptor_present {
        FieldWrite::Refused
    } else if changed {
        FieldWrite::Written
    } else {
        FieldWrite::Unchanged
    }
}

fn requested_kinds(snapshot: &SeratoWriteSnapshot) -> Vec<SeratoWriteKind> {
    SeratoWriteKind::ALL
        .into_iter()
        .filter(|kind| match kind {
            SeratoWriteKind::Cues => snapshot.cues.is_some(),
            SeratoWriteKind::Loops => snapshot.loops.is_some(),
            SeratoWriteKind::Grid => snapshot.grid.is_some(),
            SeratoWriteKind::Colour => snapshot.colour.is_some(),
        })
        .collect()
}

/// The one owned frame of `kind`, or a refusal error when the file carries
/// duplicates or an unreadable copy of it.
fn owned_frame(
    payload: &SeratoPayload,
    kind: SeratoFrameKind,
    needed: bool,
) -> anyhow::Result<Option<&super::SeratoFrame>> {
    if !needed {
        return Ok(None);
    }
    let mut frames = payload.frames.iter().filter(|frame| frame.kind == kind);
    let Some(frame) = frames.next() else {
        return Ok(None);
    };
    if frames.next().is_some() {
        anyhow::bail!(
            "duplicated {} frame; refusing to rewrite vendor frames",
            frame_name(kind)
        );
    }
    if frame.status != super::FrameStatus::Valid {
        anyhow::bail!(
            "{} frame is unreadable; refusing to rewrite vendor frames",
            frame_name(kind)
        );
    }
    Ok(Some(frame))
}

fn frame_name(kind: SeratoFrameKind) -> &'static str {
    match kind {
        SeratoFrameKind::Markers2 => "Serato Markers2",
        SeratoFrameKind::MarkersLegacy => "Serato Markers_",
        SeratoFrameKind::BeatGrid => "Serato BeatGrid",
        SeratoFrameKind::MikCuePoints => "CuePoints",
        SeratoFrameKind::MikKey => "Key",
    }
}

// ---------------------------------------------------------------------------
// Markers2
// ---------------------------------------------------------------------------

/// One Markers2 record, kept raw and in file order.
#[derive(Debug, Clone, PartialEq, Eq)]
struct RawRecord {
    name: Vec<u8>,
    payload: Vec<u8>,
}

/// A decoded Markers2 payload that still knows every raw record.
#[derive(Debug, Clone, PartialEq, Eq)]
struct RawMarkers2 {
    records: Vec<RawRecord>,
    /// Length of the payload being replaced, so padding can be preserved.
    outer_len: usize,
}

/// What a Markers2 patch changed.
#[derive(Debug, Default, Clone, PartialEq, Eq)]
struct Markers2Edits {
    cues: bool,
    loops: bool,
    colour: bool,
    /// A colour was requested but the frame has no `COLOR` record to update.
    colour_refused: bool,
    payload: Option<Vec<u8>>,
}

fn parse_markers2(payload: &[u8]) -> anyhow::Result<RawMarkers2> {
    if payload.len() < 2 || payload[0] != 1 || payload[1] != 1 {
        anyhow::bail!("Serato Markers2 payload has no 01 01 header");
    }
    let mut end = payload.len();
    while end > 2 && (payload[end - 1] == 0 || payload[end - 1].is_ascii_whitespace()) {
        end -= 1;
    }
    let decoded = decode_base64(&payload[2..end])
        .ok_or_else(|| anyhow::anyhow!("Serato Markers2 base64 could not be decoded"))?;
    if decoded.len() < 2 || decoded[0] != 1 || decoded[1] != 1 {
        anyhow::bail!("Serato Markers2 body has no 01 01 header");
    }

    let mut records = Vec::new();
    let mut pos = 2usize;
    while let Some(&first) = decoded.get(pos) {
        if first == 0 {
            // Everything after the terminator must be padding we can drop;
            // anything else is a shape this writer cannot preserve safely.
            if decoded[pos + 1..].iter().any(|byte| *byte != 0) {
                anyhow::bail!("Serato Markers2 payload has an unrepresentable tail");
            }
            break;
        }
        let Some(name_len) = decoded[pos..].iter().position(|byte| *byte == 0) else {
            anyhow::bail!("Serato Markers2 record name is unterminated");
        };
        let name = decoded[pos..pos + name_len].to_vec();
        pos += name_len + 1;
        let Some(len_bytes) = decoded.get(pos..pos + 4) else {
            anyhow::bail!("Serato Markers2 record length is truncated");
        };
        let len = u32::from_be_bytes([len_bytes[0], len_bytes[1], len_bytes[2], len_bytes[3]]);
        pos += 4;
        // Distinct from the payload `end` above: this is the end of one record.
        let record_end = pos
            .checked_add(len as usize)
            .ok_or_else(|| anyhow::anyhow!("Serato Markers2 record length overflows"))?;
        let Some(record_payload) = decoded.get(pos..record_end) else {
            anyhow::bail!("Serato Markers2 record payload is truncated");
        };
        records.push(RawRecord {
            name,
            payload: record_payload.to_vec(),
        });
        pos = record_end;
    }
    Ok(RawMarkers2 {
        records,
        outer_len: payload.len(),
    })
}

/// Re-encode a Markers2 payload: `01 01`, unpadded standard base64 of the
/// `01 01`-prefixed record stream, then NUL padding up to the old allocation
/// when it fits.
fn encode_markers2(raw: &RawMarkers2, records: &[RawRecord]) -> Vec<u8> {
    let mut binary = vec![1u8, 1];
    for record in records {
        binary.extend_from_slice(&record.name);
        binary.push(0);
        binary.extend_from_slice(&(record.payload.len() as u32).to_be_bytes());
        binary.extend_from_slice(&record.payload);
    }
    binary.push(0);

    let mut text = STANDARD.encode(&binary);
    while text.ends_with('=') {
        text.pop();
    }
    let mut out = vec![1u8, 1];
    out.extend_from_slice(text.as_bytes());
    while out.len() < raw.outer_len {
        out.push(0);
    }
    out
}

fn patch_markers2(payload: &[u8], snapshot: &SeratoWriteSnapshot) -> anyhow::Result<Markers2Edits> {
    let raw = parse_markers2(payload)?;
    let mut edits = Markers2Edits::default();

    let cues = match snapshot.cues.as_ref() {
        Some(cues) => Some(cue_map(cues)?),
        None => None,
    };
    let loops = match snapshot.loops.as_ref() {
        Some(loops) => Some(loop_map(loops)?),
        None => None,
    };
    let colour = snapshot.colour;

    let mut kept: Vec<RawRecord> = Vec::with_capacity(raw.records.len());
    let mut seen_cues = std::collections::BTreeSet::new();
    let mut seen_loops = std::collections::BTreeSet::new();
    let mut seen_colour = false;

    for record in &raw.records {
        match record.name.as_slice() {
            b"CUE" if cues.is_some() => {
                let slot = record_slot(&record.payload, MARKERS2_SLOTS, "CUE")?;
                if !seen_cues.insert(slot) {
                    anyhow::bail!("duplicated Serato Markers2 CUE slot {slot}");
                }
                match cues.as_ref().and_then(|map| map.get(&slot)) {
                    Some(cue) => {
                        let updated = patch_cue_record(&record.payload, cue)?;
                        if updated != record.payload {
                            edits.cues = true;
                        }
                        kept.push(RawRecord {
                            name: record.name.clone(),
                            payload: updated,
                        });
                    }
                    None => edits.cues = true,
                }
            }
            b"LOOP" if loops.is_some() => {
                let slot = record_slot(&record.payload, MARKERS2_SLOTS, "LOOP")?;
                if !seen_loops.insert(slot) {
                    anyhow::bail!("duplicated Serato Markers2 LOOP slot {slot}");
                }
                match loops.as_ref().and_then(|map| map.get(&slot)) {
                    Some(saved) => {
                        let updated = patch_loop_record(&record.payload, saved)?;
                        if updated != record.payload {
                            edits.loops = true;
                        }
                        kept.push(RawRecord {
                            name: record.name.clone(),
                            payload: updated,
                        });
                    }
                    None => edits.loops = true,
                }
            }
            b"COLOR" if colour.is_some() => {
                if seen_colour {
                    anyhow::bail!("duplicated Serato Markers2 COLOR record");
                }
                seen_colour = true;
                match colour.expect("requested") {
                    Some(rgb) => {
                        let updated = patch_color_record(&record.payload, rgb)?;
                        if updated != record.payload {
                            edits.colour = true;
                        }
                        kept.push(RawRecord {
                            name: record.name.clone(),
                            payload: updated,
                        });
                    }
                    None => edits.colour = true,
                }
            }
            _ => kept.push(record.clone()),
        }
    }

    if let Some(cues) = cues.as_ref() {
        for (slot, cue) in cues {
            if seen_cues.contains(slot) {
                continue;
            }
            kept.push(RawRecord {
                name: b"CUE".to_vec(),
                payload: new_cue_record(cue),
            });
            edits.cues = true;
        }
    }
    if let Some(loops) = loops.as_ref() {
        for (slot, saved) in loops {
            if seen_loops.contains(slot) {
                continue;
            }
            kept.push(RawRecord {
                name: b"LOOP".to_vec(),
                payload: new_loop_record(saved),
            });
            edits.loops = true;
        }
    }
    if matches!(colour, Some(Some(_))) && !seen_colour {
        // Only an existing `COLOR` record is ours to update; a file that lost
        // it must not silently acquire one (the adoption mask may be stale).
        edits.colour_refused = true;
    }

    if edits.cues || edits.loops || edits.colour {
        edits.payload = Some(encode_markers2(&raw, &kept));
    }
    Ok(edits)
}

fn record_slot(payload: &[u8], slots: u8, name: &str) -> anyhow::Result<u8> {
    let Some(&slot) = payload.get(1) else {
        anyhow::bail!("Serato Markers2 {name} record is shorter than its slot");
    };
    if slot >= slots {
        anyhow::bail!("Serato Markers2 {name} slot {slot} is out of range");
    }
    Ok(slot)
}

fn cue_map(cues: &[SeratoCue]) -> anyhow::Result<std::collections::BTreeMap<u8, &SeratoCue>> {
    let mut map = std::collections::BTreeMap::new();
    for cue in cues.iter().filter(|cue| cue.slot < MARKERS2_SLOTS) {
        if map.insert(cue.slot, cue).is_some() {
            anyhow::bail!("duplicated requested hot-cue slot {}", cue.slot);
        }
        validate_label(cue.label.as_deref())?;
        validate_rgb(cue.color_rgb)?;
    }
    Ok(map)
}

fn loop_map(loops: &[SeratoLoop]) -> anyhow::Result<std::collections::BTreeMap<u8, &SeratoLoop>> {
    let mut map = std::collections::BTreeMap::new();
    // Slot 8 exists only in the legacy descriptor, so dropping it here cannot
    // clear a Markers2 slot: every Markers2 `LOOP` record is slot 0–7, and a DB
    // row for such a slot is always in this map (adoption imported it) unless
    // the user deleted it, which is exactly the clear this map expresses.
    for saved in loops.iter().filter(|saved| saved.slot < MARKERS2_SLOTS) {
        if map.insert(saved.slot, saved).is_some() {
            anyhow::bail!("duplicated requested loop slot {}", saved.slot);
        }
        validate_label(saved.label.as_deref())?;
        validate_rgb(saved.color_rgb)?;
        if saved.out_ms <= saved.in_ms {
            anyhow::bail!(
                "loop slot {} ends before it starts ({} → {})",
                saved.slot,
                saved.in_ms,
                saved.out_ms
            );
        }
    }
    Ok(map)
}

fn validate_label(label: Option<&str>) -> anyhow::Result<()> {
    if let Some(label) = label {
        if label.contains('\0') {
            anyhow::bail!("label contains a NUL byte");
        }
    }
    Ok(())
}

fn validate_rgb(rgb: Option<u32>) -> anyhow::Result<()> {
    if let Some(rgb) = rgb {
        if rgb > 0x00FF_FFFF {
            anyhow::bail!("colour {rgb:#08x} is outside the 24-bit range");
        }
    }
    Ok(())
}

/// Patch a `CUE` record: position, colour and name change; the reserved bytes
/// at 0, 6, 10 and 11 and anything after the name terminator are preserved.
fn patch_cue_record(existing: &[u8], cue: &SeratoCue) -> anyhow::Result<Vec<u8>> {
    if existing.len() < 13 {
        anyhow::bail!("Serato Markers2 CUE record is too short");
    }
    let mut out = existing.to_vec();
    out[2..6].copy_from_slice(&cue.position_ms.to_be_bytes());
    let rgb = cue.color_rgb.unwrap_or(0);
    out[7] = (rgb >> 16) as u8;
    out[8] = (rgb >> 8) as u8;
    out[9] = rgb as u8;
    out.truncate(12);
    out.extend_from_slice(cue.label.as_deref().unwrap_or("").as_bytes());
    out.push(0);
    append_name_suffix(&mut out, existing, 12);
    Ok(out)
}

/// Canonical 12-byte prefix for a new `CUE` record.
fn new_cue_record(cue: &SeratoCue) -> Vec<u8> {
    let rgb = cue.color_rgb.unwrap_or(0);
    let mut out = Vec::with_capacity(13 + cue.label.as_deref().map_or(0, str::len));
    out.push(0);
    out.push(cue.slot);
    out.extend_from_slice(&cue.position_ms.to_be_bytes());
    out.push(0);
    out.push((rgb >> 16) as u8);
    out.push((rgb >> 8) as u8);
    out.push(rgb as u8);
    out.extend_from_slice(&[0, 0]);
    out.extend_from_slice(cue.label.as_deref().unwrap_or("").as_bytes());
    out.push(0);
    out
}

/// Patch a `LOOP` record: bounds, colour and name change; the reserved bytes at
/// 0 and 10–13 and the lock byte at 19 are preserved, as is anything after the
/// name terminator.
fn patch_loop_record(existing: &[u8], saved: &SeratoLoop) -> anyhow::Result<Vec<u8>> {
    if existing.len() < 20 {
        anyhow::bail!("Serato Markers2 LOOP record is too short");
    }
    let mut out = existing.to_vec();
    out[2..6].copy_from_slice(&saved.in_ms.to_be_bytes());
    out[6..10].copy_from_slice(&saved.out_ms.to_be_bytes());
    if let Some(rgb) = saved.color_rgb {
        // The RGB is ours; the alpha byte in front of it is not. Serato's own
        // default (`00 27 AA E1`) is transparent, so rewriting it would change
        // a byte nobody asked about.
        out[15] = (rgb >> 16) as u8;
        out[16] = (rgb >> 8) as u8;
        out[17] = rgb as u8;
    }
    out.truncate(20);
    out.extend_from_slice(saved.label.as_deref().unwrap_or("").as_bytes());
    out.push(0);
    append_name_suffix(&mut out, existing, 20);
    Ok(out)
}

/// Canonical 20-byte prefix for a new `LOOP` record.
fn new_loop_record(saved: &SeratoLoop) -> Vec<u8> {
    let argb = match saved.color_rgb {
        Some(rgb) => 0xFF00_0000 | (rgb & 0x00FF_FFFF),
        None => DEFAULT_LOOP_ARGB,
    };
    let mut out = Vec::with_capacity(21 + saved.label.as_deref().map_or(0, str::len));
    out.push(0);
    out.push(saved.slot);
    out.extend_from_slice(&saved.in_ms.to_be_bytes());
    out.extend_from_slice(&saved.out_ms.to_be_bytes());
    out.extend_from_slice(&[0xFF, 0xFF, 0xFF, 0xFF]);
    out.extend_from_slice(&argb.to_be_bytes());
    out.push(0);
    out.push(0);
    out.extend_from_slice(saved.label.as_deref().unwrap_or("").as_bytes());
    out.push(0);
    out
}

/// Copy whatever followed the original record's name terminator.
fn append_name_suffix(out: &mut Vec<u8>, existing: &[u8], name_start: usize) {
    let Some(rest) = existing.get(name_start..) else {
        return;
    };
    if let Some(end) = rest.iter().position(|byte| *byte == 0) {
        out.extend_from_slice(&rest[end + 1..]);
    }
}

fn patch_color_record(existing: &[u8], rgb: u32) -> anyhow::Result<Vec<u8>> {
    if existing.len() < 4 {
        anyhow::bail!("Serato Markers2 COLOR record is too short");
    }
    let mut out = existing.to_vec();
    out[1] = (rgb >> 16) as u8;
    out[2] = (rgb >> 8) as u8;
    out[3] = rgb as u8;
    Ok(out)
}

// ---------------------------------------------------------------------------
// Legacy markers
// ---------------------------------------------------------------------------

/// What a legacy patch changed.
#[derive(Debug, Default, Clone, PartialEq, Eq)]
struct LegacyEdits {
    cues: bool,
    loops: bool,
    /// A cue outside legacy slots 0–4 was requested, and no Markers2 frame
    /// exists to carry it, so the cue request was refused instead of dropping
    /// the extra slots silently.
    cues_refused: bool,
    payload: Option<Vec<u8>>,
}

fn patch_legacy(
    payload: &[u8],
    snapshot: &SeratoWriteSnapshot,
    container: Option<SeratoContainer>,
    markers2_present: bool,
) -> anyhow::Result<LegacyEdits> {
    match container {
        Some(SeratoContainer::Mp4) => patch_legacy_mp4(payload, snapshot, markers2_present),
        _ => patch_legacy_id3(payload, snapshot, markers2_present),
    }
}

fn patch_legacy_id3(
    payload: &[u8],
    snapshot: &SeratoWriteSnapshot,
    markers2_present: bool,
) -> anyhow::Result<LegacyEdits> {
    if payload.len() < LEGACY_TOTAL_LEN || payload[0] != 2 || payload[1] != 5 {
        anyhow::bail!("legacy markers payload has no 02 05 header");
    }
    let count = u32::from_be_bytes([payload[2], payload[3], payload[4], payload[5]]);
    if count != 14 {
        anyhow::bail!("legacy markers payload declares {count} entries, expected 14");
    }
    if payload[LEGACY_TOTAL_LEN..].iter().any(|byte| *byte != 0) {
        anyhow::bail!("legacy markers payload has an unrepresentable tail");
    }

    let mut out = payload.to_vec();
    let mut edits = LegacyEdits::default();

    if let Some(cues) = snapshot.cues.as_ref() {
        let selected = legacy_cue_selection(cues)?;
        if selected.unrepresentable && !markers2_present {
            edits.cues_refused = true;
        } else {
            for slot in 0..LEGACY_CUE_SLOTS {
                let entry = 6 + usize::from(slot) * LEGACY_ENTRY_LEN;
                let desired = selected.map.get(&slot).map(|cue| cue.position_ms);
                if desired.is_some_and(|ms| ms > SERATO32_MAX) {
                    anyhow::bail!(
                        "cue slot {slot} position does not fit the legacy markers layout"
                    );
                }
                let wrote = write_legacy_value(&mut out, entry, desired);
                edits.cues |= wrote;
            }
        }
    }

    if let Some(loops) = snapshot.loops.as_ref() {
        let map = legacy_loop_selection(loops)?;
        for slot in 0..LEGACY_LOOP_SLOTS {
            let entry = 6 + (usize::from(slot) + usize::from(LEGACY_CUE_SLOTS)) * LEGACY_ENTRY_LEN;
            let desired = map.get(&slot);
            if desired
                .is_some_and(|saved| saved.in_ms > SERATO32_MAX || saved.out_ms > SERATO32_MAX)
            {
                anyhow::bail!("loop slot {slot} bounds do not fit the legacy markers layout");
            }
            let (start, end) = match desired {
                Some(saved) => (Some(saved.in_ms), Some(saved.out_ms)),
                None => (None, None),
            };
            edits.loops |= write_legacy_value(&mut out, entry, start);
            edits.loops |= write_legacy_value(&mut out, entry + 5, end);
        }
    }

    if edits.cues || edits.loops {
        edits.payload = Some(out);
    }
    Ok(edits)
}

/// Requested legacy cue slots, plus whether the request also names a slot the
/// legacy descriptor cannot represent (Markers2 carries slots 0–7, legacy 0–4).
struct LegacyCueSelection<'a> {
    map: std::collections::BTreeMap<u8, &'a SeratoCue>,
    unrepresentable: bool,
}

fn legacy_cue_selection(cues: &[SeratoCue]) -> anyhow::Result<LegacyCueSelection<'_>> {
    let mut map = std::collections::BTreeMap::new();
    let mut unrepresentable = false;
    for cue in cues {
        if cue.slot >= LEGACY_CUE_SLOTS {
            unrepresentable = true;
            continue;
        }
        if map.insert(cue.slot, cue).is_some() {
            anyhow::bail!("duplicated requested hot-cue slot {}", cue.slot);
        }
    }
    Ok(LegacyCueSelection {
        map,
        unrepresentable,
    })
}

/// Requested legacy loop slots (`0..=8`), rejecting duplicates and inverted
/// bounds. Higher DB-only slots are not representable here.
fn legacy_loop_selection(
    loops: &[SeratoLoop],
) -> anyhow::Result<std::collections::BTreeMap<u8, &SeratoLoop>> {
    let mut map = std::collections::BTreeMap::new();
    for saved in loops {
        if saved.slot >= LEGACY_LOOP_SLOTS {
            continue;
        }
        if map.insert(saved.slot, saved).is_some() {
            anyhow::bail!("duplicated requested loop slot {}", saved.slot);
        }
        if saved.out_ms <= saved.in_ms {
            anyhow::bail!(
                "loop slot {} ends before it starts ({} → {})",
                saved.slot,
                saved.in_ms,
                saved.out_ms
            );
        }
    }
    Ok(map)
}

/// Patch the MP4 `markers` atom. Its 14 entries hold two plain big-endian `u32`
/// positions (`0xFFFFFFFF` unset) instead of the ID3 flag/`serato32` layout.
/// Positions, reserved bytes and colour stay as they are apart from the words
/// this request owns; the type byte is canonicalised for every touched entry
/// (Serato ignores Markers2-only cues when `markers` says a slot is unset, so a
/// promoted slot must also become a set cue). The lock byte is preserved, and
/// is only cleared when the slot becomes unset.
fn patch_legacy_mp4(
    payload: &[u8],
    snapshot: &SeratoWriteSnapshot,
    markers2_present: bool,
) -> anyhow::Result<LegacyEdits> {
    if payload.len() < MP4_LEGACY_TOTAL_LEN || payload[0] != 2 || payload[1] != 5 {
        anyhow::bail!("MP4 legacy markers payload has no 02 05 header");
    }
    let count = u32::from_be_bytes([payload[2], payload[3], payload[4], payload[5]]);
    if count != 14 {
        anyhow::bail!("MP4 legacy markers payload declares {count} entries, expected 14");
    }
    if payload[MP4_LEGACY_TOTAL_LEN..]
        .iter()
        .any(|byte| *byte != 0)
    {
        anyhow::bail!("MP4 legacy markers payload has an unrepresentable tail");
    }

    let mut out = payload.to_vec();
    let mut edits = LegacyEdits::default();

    if let Some(cues) = snapshot.cues.as_ref() {
        let selected = legacy_cue_selection(cues)?;
        if selected.unrepresentable && !markers2_present {
            edits.cues_refused = true;
        } else {
            for slot in 0..LEGACY_CUE_SLOTS {
                let entry = 6 + usize::from(slot) * MP4_LEGACY_ENTRY_LEN;
                let desired = selected.map.get(&slot).map(|cue| cue.position_ms);
                anyhow::ensure!(
                    desired != Some(MP4_LEGACY_UNSET),
                    "cue slot {slot} position collides with the MP4 unset sentinel"
                );
                edits.cues |= write_legacy_value_mp4(&mut out, entry, desired);
                let type_id = if desired.is_some() {
                    MP4_LEGACY_CUE_SET
                } else {
                    MP4_LEGACY_CUE_UNSET
                };
                edits.cues |=
                    write_legacy_type_lock_mp4(&mut out, entry, type_id, desired.is_none());
            }
        }
    }

    if let Some(loops) = snapshot.loops.as_ref() {
        let map = legacy_loop_selection(loops)?;
        for saved in map.values() {
            anyhow::ensure!(
                saved.in_ms != MP4_LEGACY_UNSET && saved.out_ms != MP4_LEGACY_UNSET,
                "loop slot {} bounds collide with the MP4 unset sentinel",
                saved.slot
            );
        }
        for slot in 0..LEGACY_LOOP_SLOTS {
            let entry =
                6 + (usize::from(slot) + usize::from(LEGACY_CUE_SLOTS)) * MP4_LEGACY_ENTRY_LEN;
            let desired = map.get(&slot);
            let (start, end) = match desired {
                Some(saved) => (Some(saved.in_ms), Some(saved.out_ms)),
                None => (None, None),
            };
            edits.loops |= write_legacy_value_mp4(&mut out, entry, start);
            edits.loops |= write_legacy_value_mp4(&mut out, entry + 4, end);
            // Unset loops keep the loop type, exactly like Serato's own export.
            edits.loops |=
                write_legacy_type_lock_mp4(&mut out, entry, MP4_LEGACY_LOOP, desired.is_none());
        }
    }

    if edits.cues || edits.loops {
        edits.payload = Some(out);
    }
    Ok(edits)
}

/// Write one MP4 position word. Returns whether anything changed.
fn write_legacy_value_mp4(entry: &mut [u8], offset: usize, value: Option<u32>) -> bool {
    let before = [
        entry[offset],
        entry[offset + 1],
        entry[offset + 2],
        entry[offset + 3],
    ];
    entry[offset..offset + 4].copy_from_slice(&value.unwrap_or(MP4_LEGACY_UNSET).to_be_bytes());
    before
        != [
            entry[offset],
            entry[offset + 1],
            entry[offset + 2],
            entry[offset + 3],
        ]
}

/// Write an MP4 legacy entry's canonical type byte, preserving its lock byte.
/// Returns whether anything changed. The lock is cleared only when the slot is
/// written as unset, never for an entry that keeps a position.
fn write_legacy_type_lock_mp4(out: &mut [u8], entry: usize, type_id: u8, clear_lock: bool) -> bool {
    let before = (out[entry + 17], out[entry + 18]);
    out[entry + 17] = type_id;
    if clear_lock {
        out[entry + 18] = 0;
    }
    before != (out[entry + 17], out[entry + 18])
}

/// Write one legacy start/end value slot (flag byte plus four `serato32` bytes).
/// Returns whether anything changed.
fn write_legacy_value(entry: &mut [u8], offset: usize, value: Option<u32>) -> bool {
    let before = [
        entry[offset],
        entry[offset + 1],
        entry[offset + 2],
        entry[offset + 3],
        entry[offset + 4],
    ];
    match value {
        Some(ms) => {
            entry[offset] = LEGACY_SET;
            entry[offset + 1..offset + 5].copy_from_slice(&serato32_encode(ms));
        }
        None => {
            entry[offset] = LEGACY_UNSET;
            entry[offset + 1..offset + 5].fill(LEGACY_UNSET);
        }
    }
    before
        != [
            entry[offset],
            entry[offset + 1],
            entry[offset + 2],
            entry[offset + 3],
            entry[offset + 4],
        ]
}

/// Inverse of [`super::serato32`]: spread a 24-bit value over four bytes with
/// the top bits of each byte unused.
fn serato32_encode(value: u32) -> [u8; 4] {
    let value = value & SERATO32_MAX;
    let a = ((value >> 16) & 0xFF) as u8;
    let b = ((value >> 8) & 0xFF) as u8;
    let c = (value & 0xFF) as u8;
    [
        (a >> 5) & 0x07,
        (((a & 0x1F) << 2) | (b >> 6)) & 0x7F,
        (((b & 0x3F) << 1) | (c >> 7)) & 0x7F,
        c & 0x7F,
    ]
}

// ---------------------------------------------------------------------------
// BeatGrid
// ---------------------------------------------------------------------------

/// Replace the grid markers, keeping the original footer and padding.
fn patch_grid(payload: &[u8], grid: &SeratoWriteGrid) -> anyhow::Result<Option<Vec<u8>>> {
    use SeratoGridMarker::{NonTerminal, Terminal};

    let original = super::beatgrid::parse(payload)
        .map_err(|()| anyhow::anyhow!("invalid original Serato BeatGrid"))?;
    let tail = &payload[6 + original.markers.len() * 8..];
    let (grid, from_database) = match grid {
        SeratoWriteGrid::Native(grid) => (grid, false),
        SeratoWriteGrid::MillisecondAnchors(grid) => (grid, true),
    };
    let count = u32::try_from(grid.markers.len())?;
    anyhow::ensure!(count > 0, "Serato BeatGrid must have a terminal marker");

    let ranges = if from_database {
        canonical_position_ranges(&grid.markers)?
    } else {
        Vec::new()
    };
    let mut old_positions = original
        .markers
        .into_iter()
        .map(grid_marker_position)
        .peekable();
    let (mut previous, mut previous_wire) = (-1.0, -1.0);
    let mut previous_beats = None;
    let mut out = Vec::new();
    out.extend_from_slice(&[1, 0]);
    out.extend_from_slice(&count.to_be_bytes());
    for (index, &marker) in grid.markers.iter().enumerate() {
        let wanted = grid_marker_position(marker);
        anyhow::ensure!(
            wanted.is_finite() && wanted >= 0.0 && wanted > previous,
            "Serato BeatGrid positions must be finite, nonnegative and increasing"
        );
        previous = wanted;

        let mut position = wanted as f32;
        if let Some(&(mut lower, mut upper)) = ranges.get(index) {
            let wanted_ms = grid_position_ms(wanted);
            // Keep sub-millisecond wire precision only for rounded DB copies.
            while old_positions.peek().is_some_and(|&time| {
                grid_position_ms(time) < wanted_ms || time <= f64::from(previous_wire)
            }) {
                old_positions.next();
            }
            if let Some(time) = old_positions.next_if(|&time| grid_position_ms(time) == wanted_ms) {
                position = time as f32;
            }
            if let Some(beats) = previous_beats {
                let (min_span, max_span) = grid_span_bounds(beats);
                lower = lower.max(f32_at_least(f64::from(previous_wire) + min_span));
                upper = upper.min(f32_at_most(f64::from(previous_wire) + max_span));
            }
            anyhow::ensure!(
                lower <= upper,
                "no wire position for Serato BeatGrid anchor at {wanted_ms} ms"
            );
            position = position.clamp(lower, upper);
            if let Some(beats) = previous_beats {
                let bpm =
                    60.0 * f64::from(beats) / (f64::from(position) - f64::from(previous_wire));
                anyhow::ensure!(
                    (20.0..=400.0).contains(&bpm),
                    "Serato BeatGrid anchor at {wanted_ms} ms is outside the canonical tempo range"
                );
            }
        }
        anyhow::ensure!(
            position.is_finite() && position > previous_wire,
            "Serato BeatGrid positions must be representable as increasing binary32 values"
        );
        previous_wire = position;

        let value = match marker {
            NonTerminal { beats_to_next, .. }
                if index + 1 < grid.markers.len() && beats_to_next > 0 =>
            {
                previous_beats = Some(beats_to_next);
                beats_to_next
            }
            Terminal { bpm, .. } if index + 1 == grid.markers.len() => {
                let bpm = bpm as f32;
                anyhow::ensure!(
                    bpm.is_finite() && bpm > 0.0,
                    "grid BPM is not representable"
                );
                bpm.to_bits()
            }
            _ => anyhow::bail!("invalid Serato BeatGrid marker at index {index}"),
        };
        out.extend_from_slice(&position.to_be_bytes());
        out.extend_from_slice(&value.to_be_bytes());
    }
    out.extend_from_slice(tail);
    Ok((out != payload).then_some(out))
}

fn grid_marker_position(marker: SeratoGridMarker) -> f64 {
    match marker {
        SeratoGridMarker::NonTerminal {
            position_seconds, ..
        }
        | SeratoGridMarker::Terminal {
            position_seconds, ..
        } => position_seconds,
    }
}

fn grid_position_ms(seconds: f64) -> f64 {
    (seconds * 1000.0).round()
}

fn grid_span_bounds(beats: u32) -> (f64, f64) {
    let numerator = 60.0 * f64::from(beats);
    (numerator / 400.0, numerator / 20.0)
}

/// Work backwards so keeping an old anchor (or rounding a new one) cannot
/// prevent later segments from fitting in their millisecond buckets.
fn canonical_position_ranges(markers: &[SeratoGridMarker]) -> anyhow::Result<Vec<(f32, f32)>> {
    let mut ranges = Vec::with_capacity(markers.len());
    for &marker in markers.iter().rev() {
        let wanted = grid_marker_position(marker);
        anyhow::ensure!(
            wanted.is_finite() && wanted >= 0.0 && (wanted as f32).is_finite(),
            "Serato BeatGrid position is not representable"
        );
        let ms = grid_position_ms(wanted);
        let mut lower = f32_at_least(((ms - 0.5) / 1000.0).max(0.0));
        let mut upper = f32_at_most((ms + 0.5) / 1000.0);
        if grid_position_ms(f64::from(lower)) < ms {
            lower = lower.next_up();
        }
        if grid_position_ms(f64::from(upper)) > ms {
            upper = upper.next_down();
        }
        if let (
            Some(&(next_lower, next_upper)),
            SeratoGridMarker::NonTerminal { beats_to_next, .. },
        ) = (ranges.last(), marker)
        {
            let (min_span, max_span) = grid_span_bounds(beats_to_next);
            lower = lower.max(f32_at_least(f64::from(next_lower) - max_span));
            upper = upper.min(f32_at_most(f64::from(next_upper) - min_span));
        }
        anyhow::ensure!(
            lower <= upper
                && grid_position_ms(f64::from(lower)) == ms
                && grid_position_ms(f64::from(upper)) == ms,
            "no wire position for Serato BeatGrid anchor at {ms} ms"
        );
        ranges.push((lower, upper));
    }
    ranges.reverse();
    Ok(ranges)
}

fn f32_at_least(value: f64) -> f32 {
    let nearest = value as f32;
    if f64::from(nearest) < value {
        nearest.next_up()
    } else {
        nearest
    }
}

fn f32_at_most(value: f64) -> f32 {
    let nearest = value as f32;
    if f64::from(nearest) > value {
        nearest.next_down()
    } else {
        nearest
    }
}
