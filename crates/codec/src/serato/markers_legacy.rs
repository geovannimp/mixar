//! Parser for the legacy `Serato Markers_` native tag payload.
//!
//! Layout: `02 05`, a big-endian `u32` marker count (always 14), fourteen
//! 22-byte entries and a four-byte footer (the track colour). Entries 0–4 are
//! cue slots 0–4, entries 5–13 are saved-loop slots 0–8. Times and colours use
//! Serato's `serato32` bit layout; the raw frame keeps every reserved, colour,
//! lock and footer byte untouched.

use super::serato32;

/// Number of legacy entries in the fixed layout.
const ENTRY_COUNT: usize = 14;
/// Bytes per legacy entry in an ID3 GEOB frame.
const ENTRY_LEN: usize = 22;
/// Bytes per legacy entry in an MP4 freeform atom.
const ENTRY_LEN_MP4: usize = 19;
/// Header (2 + 4) plus entries plus footer, ID3 layout.
const TOTAL_LEN: usize = 6 + ENTRY_COUNT * ENTRY_LEN + 4;
/// Header (2 + 4) plus entries plus footer, MP4 layout.
const TOTAL_LEN_MP4: usize = 6 + ENTRY_COUNT * ENTRY_LEN_MP4 + 4;
/// `0xFFFFFFFF` marks an unset MP4 position.
const UNSET_MP4: u32 = u32::MAX;
/// Reserved bytes in an MP4 entry, between the two positions and the colour.
const MP4_ENTRY_RESERVED: [u8; 6] = [0x00, 0xFF, 0xFF, 0xFF, 0xFF, 0x00];

/// A legacy cue entry (position only; labels and colours come from Markers2).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) struct LegacyPosition {
    pub(crate) position_ms: u32,
}

/// A legacy saved-loop entry.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) struct LegacyLoop {
    pub(crate) in_ms: u32,
    /// `None` when the entry's end-position flag is unset.
    pub(crate) out_ms: Option<u32>,
}

/// Decoded legacy markers. `None` entries are unset and never delete a Markers2
/// slot.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub(crate) struct LegacyMarkers {
    /// Cue slots 0–4.
    pub(crate) cues: [Option<LegacyPosition>; 5],
    /// Saved-loop slots 0–8.
    pub(crate) loops: [Option<LegacyLoop>; 9],
}

pub(crate) fn parse(data: &[u8]) -> Result<LegacyMarkers, ()> {
    if data.len() < TOTAL_LEN || data[0] != 2 || data[1] != 5 {
        return Err(());
    }
    let count = u32::from_be_bytes([data[2], data[3], data[4], data[5]]) as usize;
    if count != ENTRY_COUNT {
        return Err(());
    }
    // Trailing bytes beyond the documented layout are only tolerated as padding.
    if data[TOTAL_LEN..].iter().any(|b| *b != 0) {
        return Err(());
    }

    let mut out = LegacyMarkers::default();
    for index in 0..ENTRY_COUNT {
        let entry = &data[6 + index * ENTRY_LEN..6 + (index + 1) * ENTRY_LEN];
        let start_set = flag_set(entry[0])?;
        let start_ms = serato32(&entry[1..5]);
        let end_set = flag_set(entry[5])?;
        let end_ms = serato32(&entry[6..10]);

        if index < 5 {
            if start_set {
                out.cues[index] = Some(LegacyPosition {
                    position_ms: start_ms,
                });
            }
        } else if start_set {
            out.loops[index - 5] = Some(LegacyLoop {
                in_ms: start_ms,
                out_ms: end_set.then_some(end_ms),
            });
        }
    }
    Ok(out)
}

/// `00` means "set", `7f` means "unset"; anything else is corruption.
fn flag_set(byte: u8) -> Result<bool, ()> {
    match byte {
        0x00 => Ok(true),
        0x7f => Ok(false),
        _ => Err(()),
    }
}

/// Parse the MP4 19-byte entry layout of `Serato Markers_`.
///
/// Unlike the ID3 layout, each entry stores two plain big-endian `u32`
/// positions (no `serato32`), a fixed reserved span, an RGB colour, a type byte
/// and a lock flag. `0xFFFFFFFF` marks an unset position. The type byte keeps
/// Mixxx's policy: entries 0–4 are cues (type 0 or 1) and 5–13 are loops
/// (type 3).
pub(crate) fn parse_mp4(data: &[u8]) -> Result<LegacyMarkers, ()> {
    if data.len() < TOTAL_LEN_MP4 || data[0] != 2 || data[1] != 5 {
        return Err(());
    }
    let count = u32::from_be_bytes([data[2], data[3], data[4], data[5]]) as usize;
    if count != ENTRY_COUNT {
        return Err(());
    }
    // Trailing bytes beyond the documented layout are only tolerated as padding.
    if data[TOTAL_LEN_MP4..].iter().any(|b| *b != 0) {
        return Err(());
    }

    let mut out = LegacyMarkers::default();
    for index in 0..ENTRY_COUNT {
        let entry = &data[6 + index * ENTRY_LEN_MP4..6 + (index + 1) * ENTRY_LEN_MP4];
        let start_ms = u32::from_be_bytes([entry[0], entry[1], entry[2], entry[3]]);
        let end_ms = u32::from_be_bytes([entry[4], entry[5], entry[6], entry[7]]);
        if entry[8..14] != MP4_ENTRY_RESERVED {
            return Err(());
        }
        let type_id = entry[17];
        let is_loop = index >= 5;
        match type_id {
            0 | 1 if !is_loop => {}
            3 if is_loop => {}
            _ => return Err(()),
        }

        if !is_loop {
            if start_ms != UNSET_MP4 {
                out.cues[index] = Some(LegacyPosition {
                    position_ms: start_ms,
                });
            }
        } else if start_ms != UNSET_MP4 {
            // A set start with an unset end is still meaningful: it overrides a
            // Markers2 loop start while leaving that loop's end in place.
            out.loops[index - 5] = Some(LegacyLoop {
                in_ms: start_ms,
                out_ms: (end_ms != UNSET_MP4).then_some(end_ms),
            });
        }
    }
    Ok(out)
}
