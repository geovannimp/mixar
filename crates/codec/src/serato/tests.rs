//! Inline tests for the Serato/Mixed In Key reader.
//!
//! Every vector here is either a vendored upstream fixture (see
//! `fixtures/provenance.json`) or a hand-built ID3/container byte sequence for
//! a structurally interesting case. No test needs network access, a Serato
//! installation or the private acceptance sample.

use std::fs;
use std::path::{Path, PathBuf};

use base64::engine::general_purpose::STANDARD as B64;
use base64::Engine as _;
use sha2::{Digest, Sha256};

use super::*;

const FIXTURES: &str = concat!(env!("CARGO_MANIFEST_DIR"), "/src/serato/fixtures");
const TEA_LEAVES_SHA256: &str = "c568221984ddb6b37c9fbe6711b97f89fc61778d0d26a8fbe9748b098da0d376";

fn fixture(rel: &str) -> Vec<u8> {
    fs::read(Path::new(FIXTURES).join(rel)).expect("fixture bytes")
}

fn sha256_hex(bytes: &[u8]) -> String {
    let mut hasher = Sha256::new();
    hasher.update(bytes);
    format!("{:x}", hasher.finalize())
}

/// The vendored fixtures are byte-exact upstream copies; a CRLF conversion, a
/// partial checkout or an accidental edit must fail loudly instead of silently
/// changing what the decoder tests prove.
#[test]
fn vendored_fixtures_match_provenance() {
    let text = fs::read_to_string(Path::new(FIXTURES).join("provenance.json"))
        .expect("fixture provenance");
    let provenance: serde_json::Value = serde_json::from_str(&text).expect("provenance JSON");
    let files = provenance["files"].as_array().expect("fixture list");
    let entries = files
        .iter()
        .chain(std::iter::once(&provenance["sample_derived"]));
    let mut checked = 0;
    for entry in entries {
        let rel = entry["path"].as_str().expect("fixture path");
        let bytes = fixture(rel);
        let expected_len = entry["bytes"].as_u64().expect("fixture size");
        assert_eq!(bytes.len() as u64, expected_len, "{rel} size");
        let expected_hash = entry["sha256"].as_str().expect("fixture sha256");
        assert_eq!(sha256_hex(&bytes), expected_hash, "{rel} sha256");
        checked += 1;
    }
    assert!(checked >= 19, "provenance lists every vendored fixture");
}

struct TempFile {
    _dir: tempfile::TempDir,
    path: PathBuf,
}

impl TempFile {
    fn read_payload(&self) -> SeratoPayload {
        read_file_serato(&self.path).expect("read serato payload")
    }
}

fn temp_file(name: &str, bytes: &[u8]) -> TempFile {
    let dir = tempfile::tempdir().expect("tempdir");
    let path = dir.path().join(name);
    fs::write(&path, bytes).expect("write temp file");
    TempFile { _dir: dir, path }
}

fn payload_of(name: &str, bytes: &[u8]) -> SeratoPayload {
    temp_file(name, bytes).read_payload()
}

// ---------------------------------------------------------------------------
// ID3 and container builders
// ---------------------------------------------------------------------------

fn syncsafe_bytes(len: usize) -> [u8; 4] {
    assert!(len < (1 << 28), "syncsafe value out of range");
    [
        ((len >> 21) & 0x7F) as u8,
        ((len >> 14) & 0x7F) as u8,
        ((len >> 7) & 0x7F) as u8,
        (len & 0x7F) as u8,
    ]
}

fn frame(version: u8, id: &[u8; 4], flags: u16, data: &[u8]) -> Vec<u8> {
    let mut out = Vec::new();
    out.extend_from_slice(id);
    if version == 4 {
        out.extend_from_slice(&syncsafe_bytes(data.len()));
    } else {
        out.extend_from_slice(&(data.len() as u32).to_be_bytes());
    }
    out.extend_from_slice(&flags.to_be_bytes());
    out.extend_from_slice(data);
    out
}

fn id3_tag(version: u8, flags: u8, body: &[u8]) -> Vec<u8> {
    let mut out = Vec::new();
    out.extend_from_slice(b"ID3");
    out.push(version);
    out.push(0);
    out.push(flags);
    out.extend_from_slice(&syncsafe_bytes(body.len()));
    out.extend_from_slice(body);
    out
}

fn tag_with(version: u8, frames: &[Vec<u8>], padding: usize) -> Vec<u8> {
    let mut body: Vec<u8> = frames.concat();
    body.resize(body.len() + padding, 0);
    id3_tag(version, 0, &body)
}

/// A v2.4 tag holding exactly one GEOB frame — the shape most cases need.
fn single_geob(description: &str, object: &[u8]) -> Vec<u8> {
    tag_with(4, &[geob_frame(4, description, object)], 0)
}

/// Encode `text` for GEOB descriptions/filenames. Encoding 1 is BOM-qualified
/// UTF-16LE, encoding 2 is UTF-16BE, 0 is Latin-1 and 3 is UTF-8.
fn encode_text(encoding: u8, text: &str) -> Vec<u8> {
    match encoding {
        0 => text.bytes().collect(),
        3 => text.as_bytes().to_vec(),
        1 => {
            let mut out = vec![0xFF, 0xFE];
            for unit in text.encode_utf16() {
                out.extend_from_slice(&unit.to_le_bytes());
            }
            out
        }
        _ => {
            let mut out = Vec::new();
            for unit in text.encode_utf16() {
                out.extend_from_slice(&unit.to_be_bytes());
            }
            out
        }
    }
}

fn text_terminator(encoding: u8) -> &'static [u8] {
    if encoding == 1 || encoding == 2 {
        &[0, 0]
    } else {
        &[0]
    }
}

fn geob_body(encoding: u8, description: &str, object: &[u8]) -> Vec<u8> {
    let mut data = vec![encoding];
    data.extend_from_slice(b"application/octet-stream");
    data.push(0);
    data.extend_from_slice(text_terminator(encoding)); // empty filename
    data.extend_from_slice(&encode_text(encoding, description));
    data.extend_from_slice(text_terminator(encoding));
    data.extend_from_slice(object);
    data
}

fn geob_frame(version: u8, description: &str, object: &[u8]) -> Vec<u8> {
    frame(version, b"GEOB", 0, &geob_body(0, description, object))
}

fn uint32(value: u32) -> [u8; 4] {
    value.to_be_bytes()
}

/// `serato32` encoding, the inverse of the reader's decoder, used only for
/// building inputs; golden vectors below check the decoder against raw bytes.
fn serato32_encode(value: u32) -> [u8; 4] {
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

/// Build a logical `Serato Markers2` payload from raw records.
fn markers2_payload(records: &[(&str, Vec<u8>)]) -> Vec<u8> {
    let mut binary = vec![1u8, 1];
    for (name, payload) in records {
        binary.extend_from_slice(name.as_bytes());
        binary.push(0);
        binary.extend_from_slice(&uint32(payload.len() as u32));
        binary.extend_from_slice(payload);
    }
    binary.push(0);

    let mut out = vec![1u8, 1];
    out.extend_from_slice(B64.encode(binary).as_bytes());
    out
}

fn cue_record(slot: u8, position_ms: u32, rgb: [u8; 3], name: &str) -> Vec<u8> {
    let mut out = vec![0, slot];
    out.extend_from_slice(&uint32(position_ms));
    out.push(0);
    out.extend_from_slice(&rgb);
    out.extend_from_slice(&[0, 0]);
    out.extend_from_slice(name.as_bytes());
    out.push(0);
    out
}

fn loop_record(
    slot: u8,
    start_ms: u32,
    end_ms: u32,
    rgb: [u8; 3],
    lock: u8,
    name: &str,
) -> Vec<u8> {
    let mut out = vec![0, slot];
    out.extend_from_slice(&uint32(start_ms));
    out.extend_from_slice(&uint32(end_ms));
    out.extend_from_slice(&[0xFF, 0xFF, 0xFF, 0xFF]);
    out.extend_from_slice(&[0, rgb[0], rgb[1], rgb[2]]);
    out.extend_from_slice(&[0, lock]);
    out.extend_from_slice(name.as_bytes());
    out.push(0);
    out
}

fn color_record(rgb: [u8; 3]) -> Vec<u8> {
    vec![0, rgb[0], rgb[1], rgb[2]]
}

fn bpm_lock_record(locked: bool) -> Vec<u8> {
    vec![u8::from(locked)]
}

struct LegacyEntry {
    start: Option<u32>,
    end: Option<u32>,
    color: u32,
}

fn legacy_payload(entries: &[LegacyEntry; 14]) -> Vec<u8> {
    let mut out = vec![2u8, 5];
    out.extend_from_slice(&uint32(14));
    for entry in entries {
        match entry.start {
            Some(start) => {
                out.push(0);
                out.extend_from_slice(&serato32_encode(start));
            }
            None => {
                out.push(0x7F);
                out.extend_from_slice(&[0x7F; 4]);
            }
        }
        match entry.end {
            Some(end) => {
                out.push(0);
                out.extend_from_slice(&serato32_encode(end));
            }
            None => {
                out.push(0x7F);
                out.extend_from_slice(&[0x7F; 4]);
            }
        }
        out.extend_from_slice(&[0, 0x7F, 0x7F, 0x7F, 0x7F, 0x7F]);
        out.extend_from_slice(&serato32_encode(entry.color));
        out.extend_from_slice(&[0, 0]);
    }
    out.extend_from_slice(&serato32_encode(0xFFFFFF));
    out
}

fn unset_legacy() -> LegacyEntry {
    LegacyEntry {
        start: None,
        end: None,
        color: 0,
    }
}

fn empty_legacy() -> [LegacyEntry; 14] {
    std::array::from_fn(|_| unset_legacy())
}

fn grid_payload(markers: &[(f32, u32)]) -> Vec<u8> {
    let mut out = vec![1u8, 0];
    out.extend_from_slice(&uint32(markers.len() as u32));
    for (index, (position, value)) in markers.iter().enumerate() {
        out.extend_from_slice(&position.to_be_bytes());
        if index + 1 == markers.len() {
            out.extend_from_slice(&value.to_be_bytes());
        } else {
            out.extend_from_slice(&uint32(*value));
        }
    }
    out.push(0x37);
    out
}

fn mik_json(value: serde_json::Value) -> Vec<u8> {
    serde_json::to_vec(&value).expect("json")
}

fn mik_body(value: serde_json::Value) -> Vec<u8> {
    B64.encode(mik_json(value)).into_bytes()
}

fn cue_points_body(times: &[f64]) -> Vec<u8> {
    let cues: Vec<serde_json::Value> = times
        .iter()
        .map(|time| serde_json::json!({"time": time, "name": ""}))
        .collect();
    mik_body(serde_json::json!({
        "cues": cues,
        "source": "mixedinkey",
        "algorithm": 14
    }))
}

fn key_body(key: &str) -> Vec<u8> {
    mik_body(serde_json::json!({
        "key": key,
        "source": "mixedinkey",
        "algorithm": 94
    }))
}

fn wav_with(chunks: &[(&[u8; 4], &[u8])]) -> Vec<u8> {
    let mut payload = Vec::new();
    for (id, data) in chunks {
        payload.extend_from_slice(*id);
        payload.extend_from_slice(&(data.len() as u32).to_le_bytes());
        payload.extend_from_slice(data);
        if data.len() % 2 == 1 {
            payload.push(0);
        }
    }
    let mut out = Vec::new();
    out.extend_from_slice(b"RIFF");
    out.extend_from_slice(&(payload.len() as u32 + 4).to_le_bytes());
    out.extend_from_slice(b"WAVE");
    out.extend_from_slice(&payload);
    out
}

fn aiff_with(form: &[u8; 4], chunks: &[(&[u8; 4], &[u8])]) -> Vec<u8> {
    let mut payload = Vec::new();
    for (id, data) in chunks {
        payload.extend_from_slice(*id);
        payload.extend_from_slice(&(data.len() as u32).to_be_bytes());
        payload.extend_from_slice(data);
        if data.len() % 2 == 1 {
            payload.push(0);
        }
    }
    let mut out = Vec::new();
    out.extend_from_slice(b"FORM");
    out.extend_from_slice(&(payload.len() as u32 + 4).to_be_bytes());
    out.extend_from_slice(form);
    out.extend_from_slice(&payload);
    out
}

/// Minimal standalone FLAC: `fLaC`, a valid STREAMINFO block and, unless
/// `comments` is empty, one VORBIS_COMMENT block carrying the raw values.
fn flac_with(comments: &[(&str, &[u8])]) -> Vec<u8> {
    flac_with_comment_tail(comments, &[])
}

/// Like [`flac_with`], with extra raw bytes appended inside the
/// VORBIS_COMMENT block after the declared items.
fn flac_with_comment_tail(comments: &[(&str, &[u8])], tail: &[u8]) -> Vec<u8> {
    let mut streaminfo = Vec::new();
    streaminfo.extend_from_slice(&4_096u16.to_be_bytes()); // minimum block size
    streaminfo.extend_from_slice(&4_096u16.to_be_bytes()); // maximum block size
    streaminfo.extend_from_slice(&[0, 0, 0]); // minimum frame size unknown
    streaminfo.extend_from_slice(&[0, 0, 0]); // maximum frame size unknown
                                              // Sample rate 44.1 kHz, stereo, 16 bits per sample, zero total samples.
    let packed = (44_100u64 << 44) | (1u64 << 41) | (15u64 << 36);
    streaminfo.extend_from_slice(&packed.to_be_bytes());
    streaminfo.extend_from_slice(&[0u8; 16]); // MD5 of the unencoded audio
    assert_eq!(streaminfo.len(), 34);

    let mut out = Vec::new();
    out.extend_from_slice(b"fLaC");
    out.push(u8::from(comments.is_empty()) << 7); // STREAMINFO, last if empty
    out.extend_from_slice(&(streaminfo.len() as u32).to_be_bytes()[1..]);
    out.extend_from_slice(&streaminfo);

    if !comments.is_empty() {
        let vendor = b"mixar serato fixture";
        let mut body = Vec::new();
        body.extend_from_slice(&(vendor.len() as u32).to_le_bytes());
        body.extend_from_slice(vendor);
        body.extend_from_slice(&(comments.len() as u32).to_le_bytes());
        for (key, value) in comments {
            let mut item = format!("{key}=").into_bytes();
            item.extend_from_slice(value);
            body.extend_from_slice(&(item.len() as u32).to_le_bytes());
            body.extend_from_slice(&item);
        }
        body.extend_from_slice(tail);
        out.push(0x80 | 4); // VORBIS_COMMENT, last
        out.extend_from_slice(&(body.len() as u32).to_be_bytes()[1..]);
        out.extend_from_slice(&body);
    }
    out
}

/// One MP4 atom: big-endian size, four-byte identifier, payload.
fn mp4_atom(id: &[u8; 4], data: &[u8]) -> Vec<u8> {
    let mut out = Vec::new();
    out.extend_from_slice(&(u32::try_from(8 + data.len()).unwrap()).to_be_bytes());
    out.extend_from_slice(id);
    out.extend_from_slice(data);
    out
}

/// Minimal MP4/M4A carrying the given `com.serato.dj` freeform atoms.
fn mp4_with(values: &[(&str, &[u8])]) -> Vec<u8> {
    let typed: Vec<(&str, &[u8], u32)> = values
        .iter()
        .map(|(name, value)| (*name, *value, 1))
        .collect();
    mp4_with_typed(&typed)
}

/// Like [`mp4_with`], but with an explicit MP4 `data` atom type code.
fn mp4_with_typed(values: &[(&str, &[u8], u32)]) -> Vec<u8> {
    let mut ftyp = Vec::new();
    ftyp.extend_from_slice(b"M4A ");
    ftyp.extend_from_slice(&0u32.to_be_bytes());
    ftyp.extend_from_slice(b"M4A ");
    ftyp.extend_from_slice(b"isom");
    ftyp.extend_from_slice(b"mp42");

    let mut ilst_body = Vec::new();
    for (name, value, data_type) in values {
        let mut data = Vec::new();
        data.extend_from_slice(&data_type.to_be_bytes());
        data.extend_from_slice(&0u32.to_be_bytes()); // locale
        data.extend_from_slice(value);
        let mut freeform = Vec::new();
        freeform.extend_from_slice(&mp4_atom(b"mean", b"\0\0\0\0com.serato.dj"));
        freeform.extend_from_slice(&mp4_atom(
            b"name",
            &[&[0u8; 4][..], name.as_bytes()].concat(),
        ));
        freeform.extend_from_slice(&mp4_atom(b"data", &data));
        ilst_body.extend_from_slice(&mp4_atom(b"----", &freeform));
    }

    let ilst = mp4_atom(b"ilst", &ilst_body);
    let mut meta_body = Vec::new();
    meta_body.extend_from_slice(&0u32.to_be_bytes()); // full atom version/flags
    meta_body.extend_from_slice(&ilst);

    let mut moov_body = Vec::new();
    moov_body.extend_from_slice(&mp4_atom(b"udta", &mp4_atom(b"meta", &meta_body)));

    let mut out = mp4_atom(b"ftyp", &ftyp);
    out.extend_from_slice(&mp4_atom(b"moov", &moov_body));
    out
}

/// The stored carrier value for `payload`: base64 of the shared
/// `application/octet-stream\0\0<field>\0` envelope.
fn carrier_value(field: &str, payload: &[u8]) -> Vec<u8> {
    let mut envelope = b"application/octet-stream\0\0".to_vec();
    envelope.extend_from_slice(field.as_bytes());
    envelope.push(0);
    envelope.extend_from_slice(payload);
    B64.encode(&envelope).into_bytes()
}

/// Insert a newline every 72 characters, as Serato's stored values do.
fn wrap72(text: &[u8]) -> Vec<u8> {
    let mut out = Vec::new();
    for (index, chunk) in text.chunks(72).enumerate() {
        if index > 0 {
            out.push(b'\n');
        }
        out.extend_from_slice(chunk);
    }
    out
}

/// Apply ID3 unsynchronisation: insert `00` after every `FF` that is followed
/// by `00` or a byte >= `E0`, and at the end of the data.
fn unsynchronise(data: &[u8]) -> Vec<u8> {
    let mut out = Vec::with_capacity(data.len());
    for (index, byte) in data.iter().enumerate() {
        out.push(*byte);
        if *byte == 0xFF {
            let next = data.get(index + 1).copied();
            if next.is_none() || next == Some(0x00) || next.is_some_and(|b| b >= 0xE0) {
                out.push(0x00);
            }
        }
    }
    out
}

fn frames_by_kind(payload: &SeratoPayload, kind: SeratoFrameKind) -> Vec<&SeratoFrame> {
    payload.frames.iter().filter(|f| f.kind == kind).collect()
}

/// Status of the first frame of `kind`; every test that asserts a status goes
/// through this one helper.
fn status_of(payload: &SeratoPayload, kind: SeratoFrameKind) -> FrameStatus {
    frames_by_kind(payload, kind)
        .first()
        .map(|frame| frame.status)
        .expect("frame of that kind")
}

// ---------------------------------------------------------------------------
// Acceptance sample (fixture `tea-leaves.id3`)
// ---------------------------------------------------------------------------

const TEA_LEAVES_CUES: [(u8, u32, u32, &str); 8] = [
    (0, 510, 0xCC0000, "Energy 8"),
    (1, 12_661, 0xCC8800, "Energy 7"),
    (2, 30_888, 0x0000CC, "Energy 7"),
    (3, 55_190, 0xCCCC00, "Energy 7"),
    (4, 85_568, 0x00CC00, "Energy 7"),
    (5, 146_323, 0xCC00CC, "Energy 7"),
    (6, 158_475, 0x00CCCC, "Energy 7"),
    (7, 182_777, 0x8800CC, "Energy 4"),
];

fn tea_leaves() -> Vec<u8> {
    let bytes = fixture("tea-leaves.id3");
    assert_eq!(bytes.len(), 1464, "fixture size");
    assert_eq!(sha256_hex(&bytes), TEA_LEAVES_SHA256, "fixture hash");
    bytes
}

#[test]
fn tea_leaves_tag_decodes_the_full_oracle() {
    let payload = payload_of("tea-leaves.id3", &tea_leaves());

    assert!(payload.scan_complete);
    assert_eq!(payload.frames.len(), 5, "only the five vendor frames");
    assert_eq!(
        payload
            .frames
            .iter()
            .map(|f| (f.kind, f.status))
            .collect::<Vec<_>>(),
        vec![
            (SeratoFrameKind::MarkersLegacy, FrameStatus::Valid),
            (SeratoFrameKind::Markers2, FrameStatus::Valid),
            (SeratoFrameKind::BeatGrid, FrameStatus::Valid),
            (SeratoFrameKind::MikCuePoints, FrameStatus::Valid),
            (SeratoFrameKind::MikKey, FrameStatus::Valid),
        ]
    );

    let cues: Vec<(u8, u32, Option<u32>, Option<&str>)> = payload
        .cues
        .iter()
        .map(|cue| {
            (
                cue.slot,
                cue.position_ms,
                cue.color_rgb,
                cue.label.as_deref(),
            )
        })
        .collect();
    let expected: Vec<(u8, u32, Option<u32>, Option<&str>)> = TEA_LEAVES_CUES
        .iter()
        .map(|(slot, ms, rgb, label)| (*slot, *ms, Some(*rgb), Some(*label)))
        .collect();
    assert_eq!(cues, expected);

    assert!(payload.loops.is_empty());
    assert_eq!(payload.color_rgb, Some(0x00FF_FFFF), "track colour #FFFFFF");
    assert_eq!(payload.bpm_locked, Some(false));

    let grid = payload.beatgrid.as_ref().expect("beat grid");
    assert_eq!(grid.markers.len(), 1);
    match grid.markers[0] {
        SeratoGridMarker::Terminal {
            position_seconds,
            bpm,
        } => {
            assert_eq!(position_seconds, 3.191_995_382_308_96);
            assert_eq!(bpm, 79.0);
        }
        other => panic!("expected a terminal marker, got {other:?}"),
    }

    assert_eq!(payload.mik_key.as_deref(), Some("5A"));
    // The Mixed In Key frames stay byte-for-byte available.
    let key_frame = &frames_by_kind(&payload, SeratoFrameKind::MikKey)[0].payload;
    let key_json: serde_json::Value =
        serde_json::from_slice(&B64.decode(key_frame).expect("base64")).expect("json");
    assert_eq!(
        key_json,
        serde_json::json!({"key": "5A", "source": "mixedinkey", "algorithm": 94})
    );
    let cue_points = &frames_by_kind(&payload, SeratoFrameKind::MikCuePoints)[0].payload;
    let decoded: serde_json::Value =
        serde_json::from_slice(&B64.decode(cue_points).expect("base64")).expect("json");
    assert_eq!(decoded["source"], "mixedinkey");
    assert_eq!(decoded["algorithm"], 14);
    assert_eq!(decoded["cues"].as_array().expect("cues").len(), 8);
}

#[test]
fn tea_leaves_only_five_cues_come_from_legacy() {
    let payload = payload_of("tea-leaves.id3", &tea_leaves());
    let legacy = frames_by_kind(&payload, SeratoFrameKind::MarkersLegacy)[0]
        .payload
        .clone();
    let markers2 = frames_by_kind(&payload, SeratoFrameKind::Markers2)[0]
        .payload
        .clone();
    let legacy_only = payload_of("legacy-only.mp3", &single_geob("Serato Markers_", &legacy));
    assert_eq!(
        legacy_only
            .cues
            .iter()
            .map(|cue| cue.slot)
            .collect::<Vec<_>>(),
        vec![0, 1, 2, 3, 4]
    );
    assert!(legacy_only.cues.iter().all(|cue| cue.label.is_none()));
    assert!(legacy_only.cues.iter().all(|cue| cue.color_rgb.is_none()));

    let markers2_only = payload_of(
        "markers2-only.mp3",
        &single_geob("Serato Markers2", &markers2),
    );
    assert_eq!(markers2_only.cues.len(), 8);
    assert_eq!(markers2_only.cues[7].label.as_deref(), Some("Energy 4"));
}

#[test]
fn serato32_golden_vectors_match_the_native_layout() {
    // Raw bytes from the native format documentation.
    assert_eq!(serato32(&[0x00, 0x0D, 0x2A, 0x58]), 218_456);
    assert_eq!(serato32(&[0x06, 0x30, 0x00, 0x00]), 0xCC_0000);
    assert_eq!(serato32(&[0x00, 0x00, 0x03, 0x54]), 468);
    assert_eq!(serato32(&[0x00, 0x00, 0x00, 0x6C]), 108);
}

// ---------------------------------------------------------------------------
// Native marker formats and merge
// ---------------------------------------------------------------------------

#[test]
fn legacy_positions_win_while_markers2_labels_and_colours_stay() {
    let markers2 = markers2_payload(&[
        ("COLOR", color_record([0x99, 0xFF, 0x99])),
        ("CUE", cue_record(0, 1_000, [0xAA, 0x00, 0x00], "Intro")),
        ("CUE", cue_record(1, 2_000, [0x00, 0xAA, 0x00], "Drop")),
        ("BPMLOCK", bpm_lock_record(false)),
    ]);
    let mut entries = empty_legacy();
    // Entry 1 is set and wins that slot's position; entry 0 is unset and must
    // not delete the Markers2 cue in slot 0.
    entries[1] = LegacyEntry {
        start: Some(5_000),
        end: None,
        color: 0,
    };
    let legacy = legacy_payload(&entries);

    let payload = payload_of(
        "merge.mp3",
        &tag_with(
            4,
            &[
                geob_frame(4, "Serato Markers_", &legacy),
                geob_frame(4, "Serato Markers2", &markers2),
            ],
            0,
        ),
    );

    assert_eq!(payload.cues.len(), 2);
    assert_eq!(payload.cues[0].slot, 0);
    assert_eq!(
        payload.cues[0].position_ms, 1_000,
        "unset legacy is a no-op"
    );
    assert_eq!(payload.cues[0].label.as_deref(), Some("Intro"));
    assert_eq!(payload.cues[0].color_rgb, Some(0xAA_0000));
    assert_eq!(payload.cues[1].slot, 1);
    assert_eq!(payload.cues[1].position_ms, 5_000, "legacy start wins");
    assert_eq!(
        payload.cues[1].label.as_deref(),
        Some("Drop"),
        "the Markers2 name stays"
    );
    assert_eq!(payload.cues[1].color_rgb, Some(0x00AA00));
    assert_eq!(payload.color_rgb, Some(0x99FF99));
}

#[test]
fn markers2_slots_five_to_seven_survive_a_legacy_merge() {
    let mut records: Vec<(&str, Vec<u8>)> = vec![("COLOR", color_record([0xFF, 0xFF, 0xFF]))];
    for slot in 0..8u8 {
        records.push((
            "CUE",
            cue_record(slot, u32::from(slot) * 1_000, [0x00, 0x00, 0xCC], "cue"),
        ));
    }
    let markers2 = markers2_payload(&records);
    let mut entries = empty_legacy();
    entries[0] = LegacyEntry {
        start: Some(7_500),
        end: None,
        color: 0,
    };
    let legacy = legacy_payload(&entries);

    let payload = payload_of(
        "slots.mp3",
        &tag_with(
            4,
            &[
                geob_frame(4, "Serato Markers_", &legacy),
                geob_frame(4, "Serato Markers2", &markers2),
            ],
            0,
        ),
    );
    assert_eq!(payload.cues.len(), 8);
    assert_eq!(payload.cues[0].position_ms, 7_500);
    assert_eq!(payload.cues[7].position_ms, 7_000);
    assert_eq!(payload.cues[7].label.as_deref(), Some("cue"));
}

#[test]
fn saved_loops_fixture_decodes() {
    let payload = payload_of(
        "saved-loops.mp3",
        &tag_with(
            4,
            &[geob_frame(
                4,
                "Serato Markers2",
                &fixture("markers2/saved-loops.octet-stream"),
            )],
            0,
        ),
    );
    assert_eq!(payload.loops.len(), 4);
    for (index, saved) in payload.loops.iter().enumerate() {
        assert_eq!(usize::from(saved.slot), index);
        assert_eq!(saved.in_ms, 0);
        assert_eq!(saved.out_ms, 2_086);
        assert_eq!(saved.color_rgb, Some(0x27_AAE1));
    }
    assert_eq!(payload.loops[0].label, None);
    assert_eq!(payload.loops[3].label.as_deref(), Some("Test"));
    assert_eq!(payload.color_rgb, Some(0xFF_FFFF));
    assert!(frames_by_kind(&payload, SeratoFrameKind::Markers2)[0]
        .payload
        .starts_with(b"\x01\x01"));
}

#[test]
fn legacy_saved_loops_merge_and_slot_eight_survives() {
    let markers2 = markers2_payload(&[
        ("COLOR", color_record([0xFF, 0xFF, 0xFF])),
        (
            "LOOP",
            loop_record(0, 100, 900, [0x11, 0x22, 0x33], 0, "keep"),
        ),
        ("BPMLOCK", bpm_lock_record(false)),
    ]);
    let legacy = fixture("markers_/saved-loops.octet-stream");

    let payload = payload_of(
        "legacy-loops.mp3",
        &tag_with(
            4,
            &[
                geob_frame(4, "Serato Markers_", &legacy),
                geob_frame(4, "Serato Markers2", &markers2),
            ],
            0,
        ),
    );

    // Legacy entries 5–8 are loop slots 0–3 at 0→2086 ms.
    assert_eq!(payload.loops.len(), 4);
    for saved in &payload.loops {
        assert_eq!(saved.in_ms, 0);
        assert_eq!(saved.out_ms, 2_086);
    }
    // Slot 0 keeps Markers2's label/colour but takes the legacy bounds.
    assert_eq!(payload.loops[0].label.as_deref(), Some("keep"));
    assert_eq!(payload.loops[0].color_rgb, Some(0x11_2233));
    // Legacy-only slots carry no label/colour.
    assert_eq!(payload.loops[3].slot, 3);
    assert_eq!(payload.loops[3].label, None);
    assert_eq!(payload.loops[3].color_rgb, None);

    // A loop that is only reachable through legacy entry 13 (slot 8) survives.
    let mut entries = empty_legacy();
    entries[13] = LegacyEntry {
        start: Some(1_000),
        end: Some(4_000),
        color: 0,
    };
    let payload = payload_of(
        "legacy-slot-8.mp3",
        &tag_with(
            4,
            &[geob_frame(4, "Serato Markers_", &legacy_payload(&entries))],
            0,
        ),
    );
    assert_eq!(payload.loops.len(), 1);
    assert_eq!(payload.loops[0].slot, 8);
    assert_eq!(payload.loops[0].in_ms, 1_000);
    assert_eq!(payload.loops[0].out_ms, 4_000);
}

#[test]
fn merged_loop_with_unusable_bounds_is_dropped() {
    let markers2 = markers2_payload(&[
        ("COLOR", color_record([0xFF, 0xFF, 0xFF])),
        ("LOOP", loop_record(0, 1_000, 2_000, [0, 0, 0], 0, "")),
    ]);
    let mut entries = empty_legacy();
    // Legacy start after the Markers2 end makes the merged loop unusable.
    entries[5] = LegacyEntry {
        start: Some(5_000),
        end: None,
        color: 0,
    };
    let payload = payload_of(
        "bad-loop.mp3",
        &tag_with(
            4,
            &[
                geob_frame(4, "Serato Markers_", &legacy_payload(&entries)),
                geob_frame(4, "Serato Markers2", &markers2),
            ],
            0,
        ),
    );
    assert!(payload.loops.is_empty());
}

#[test]
fn tracklist_colour_is_exact_not_snapped() {
    let payload = payload_of(
        "tracklist-colour.mp3",
        &tag_with(
            4,
            &[geob_frame(
                4,
                "Serato Markers2",
                &fixture("markers2/tracklist-color.octet-stream"),
            )],
            0,
        ),
    );
    assert_eq!(payload.color_rgb, Some(0x99_FF99));
}

#[test]
fn flip_records_are_preserved_byte_for_byte() {
    let payload = payload_of(
        "flips.mp3",
        &tag_with(
            4,
            &[geob_frame(
                4,
                "Serato Markers2",
                &fixture("markers2/flips.octet-stream"),
            )],
            0,
        ),
    );
    let flips: Vec<&OpaqueRecord> = payload
        .opaque_records
        .iter()
        .filter(|record| record.record_type == b"FLIP")
        .collect();
    assert_eq!(flips.len(), 3);
    assert_eq!(flips[0].payload.len(), 187);
    assert_eq!(
        sha256_hex(&flips[0].payload),
        "c8b0fd1a2842445368a14abfbb01a5c3fcd73ddb646d7361ca9cb123bf5eaac6"
    );
    assert_eq!(payload.cues.len(), 3);
    assert_eq!(payload.bpm_locked, Some(false));
}

#[test]
fn very_long_names_and_one_char_too_long_base64_decode() {
    let payload = payload_of(
        "very-long-names.mp3",
        &tag_with(
            4,
            &[geob_frame(
                4,
                "Serato Markers2",
                &fixture("markers2/very-long-names.octet-stream"),
            )],
            0,
        ),
    );
    assert!(payload.scan_complete);
    assert_eq!(payload.cues.len(), 8);
    assert_eq!(payload.loops.len(), 8);
    assert!(payload.cues[0]
        .label
        .as_deref()
        .is_some_and(|label| label.len() > 40));
}

#[test]
fn unpadded_and_wrapped_base64_decode() {
    let logical = fixture("markers2/hotcue-colors.octet-stream");
    // Strip padding and wrap with CRLF whitespace like real files do.
    let mut text: Vec<u8> = logical[2..].to_vec();
    while text.last() == Some(&b'=') {
        text.pop();
    }
    let mut wrapped = vec![1u8, 1];
    for (index, byte) in text.iter().enumerate() {
        if index > 0 && index % 72 == 0 {
            wrapped.extend_from_slice(b"\r\n");
        }
        wrapped.push(*byte);
    }
    wrapped.extend_from_slice(&[0u8; 16]);

    let payload = payload_of("unpadded.mp3", &single_geob("Serato Markers2", &wrapped));
    assert_eq!(payload.cues.len(), 8);
    assert_eq!(payload.cues[0].color_rgb, Some(0xCC_0000));
}

// ---------------------------------------------------------------------------
// Beat grid
// ---------------------------------------------------------------------------

#[test]
fn changing_tempo_grid_decodes_exactly() {
    let payload = payload_of(
        "changing-tempo.mp3",
        &tag_with(
            4,
            &[geob_frame(
                4,
                "Serato BeatGrid",
                &fixture("beatgrid/manual-beatgrid-changing-tempo.octet-stream"),
            )],
            0,
        ),
    );
    let grid = payload.beatgrid.expect("grid");
    assert_eq!(grid.markers.len(), 8);
    let mut starts = Vec::new();
    let mut counts = Vec::new();
    for marker in &grid.markers {
        match *marker {
            SeratoGridMarker::NonTerminal {
                position_seconds,
                beats_to_next,
            } => {
                starts.push(position_seconds);
                counts.push(beats_to_next);
            }
            SeratoGridMarker::Terminal {
                position_seconds,
                bpm,
            } => {
                starts.push(position_seconds);
                assert_eq!(bpm, 116.995_559_692_382_81);
            }
        }
    }
    assert_eq!(
        starts
            .iter()
            .map(|s| (s * 1000.0).round() as i64)
            .collect::<Vec<_>>(),
        vec![71, 16_470, 36_892, 239_980, 244_096, 301_660, 350_927, 424_703]
    );
    assert_eq!(counts, vec![32, 40, 396, 8, 112, 96, 144]);
}

#[test]
fn analyzed_grid_decodes() {
    let payload = payload_of(
        "analyzed-grid.mp3",
        &tag_with(
            4,
            &[geob_frame(
                4,
                "Serato BeatGrid",
                &fixture("beatgrid/analyzed.octet-stream"),
            )],
            0,
        ),
    );
    let grid = payload.beatgrid.expect("grid");
    assert_eq!(grid.markers.len(), 1);
    assert_eq!(
        grid.markers[0],
        SeratoGridMarker::Terminal {
            position_seconds: 0.304_994_344_711_303_7,
            bpm: 115.0,
        }
    );
}

#[test]
fn invalid_grids_are_rejected() {
    let cases: Vec<Vec<u8>> = vec![
        // Empty marker list.
        vec![1, 0, 0, 0, 0, 0, 0x37],
        // Zero BPM.
        grid_payload(&[(1.0, 0.0f32.to_bits())]),
        // Negative position.
        grid_payload(&[(-1.0, 79.0f32.to_bits())]),
        // Non-monotonic positions.
        grid_payload(&[(2.0, 4), (1.0, 79.0f32.to_bits())]),
        // Zero beats between markers.
        grid_payload(&[(1.0, 0), (2.0, 79.0f32.to_bits())]),
        // Truncated marker array.
        vec![1, 0, 0, 0, 0, 2, 0x40, 0x00, 0x00, 0x00],
    ];
    for (index, case) in cases.iter().enumerate() {
        let payload = payload_of(
            &format!("bad-grid-{index}.mp3"),
            &single_geob("Serato BeatGrid", case),
        );
        assert!(payload.beatgrid.is_none(), "case {index} must be rejected");
        let frames = frames_by_kind(&payload, SeratoFrameKind::BeatGrid);
        assert_eq!(frames.len(), 1);
        assert_eq!(frames[0].status, FrameStatus::Invalid);
    }
}

// ---------------------------------------------------------------------------
// Mixed In Key
// ---------------------------------------------------------------------------

#[test]
fn mik_cues_are_a_fallback_only() {
    let times = [
        510.0, 12_661.0, 30_888.0, 55_190.0, 85_568.0, 146_323.0, 158_475.0, 182_777.0,
    ];
    let cue_points = cue_points_body(&times);

    // A grid alone does not suppress the fallback.
    let payload = payload_of(
        "mik-grid.mp3",
        &tag_with(
            4,
            &[
                geob_frame(
                    4,
                    "Serato BeatGrid",
                    &fixture("beatgrid/analyzed.octet-stream"),
                ),
                geob_frame(4, "CuePoints", &cue_points),
            ],
            0,
        ),
    );
    assert_eq!(
        payload
            .cues
            .iter()
            .map(|c| (c.slot, c.position_ms, c.label.clone()))
            .collect::<Vec<_>>(),
        times
            .iter()
            .enumerate()
            .map(|(slot, ms)| (slot as u8, *ms as u32, None))
            .collect::<Vec<_>>()
    );

    // A valid but empty Markers2 frame suppresses the fallback.
    let empty_markers2 = markers2_payload(&[
        ("COLOR", color_record([0xFF, 0xFF, 0xFF])),
        ("BPMLOCK", bpm_lock_record(false)),
    ]);
    let payload = payload_of(
        "mik-empty-markers.mp3",
        &tag_with(
            4,
            &[
                geob_frame(4, "Serato Markers2", &empty_markers2),
                geob_frame(4, "CuePoints", &cue_points),
            ],
            0,
        ),
    );
    assert!(payload.cues.is_empty());
    assert_eq!(
        status_of(&payload, SeratoFrameKind::MikCuePoints),
        FrameStatus::Valid
    );

    // A malformed markers frame also suppresses it.
    let payload = payload_of(
        "mik-invalid-markers.mp3",
        &tag_with(
            4,
            &[
                geob_frame(4, "Serato Markers2", b"\x01\x01@@@"),
                geob_frame(4, "CuePoints", &cue_points),
            ],
            0,
        ),
    );
    assert!(payload.cues.is_empty());
    assert_eq!(
        status_of(&payload, SeratoFrameKind::Markers2),
        FrameStatus::Invalid
    );

    // A legacy markers frame alone also suppresses it.
    let payload = payload_of(
        "mik-legacy-markers.mp3",
        &tag_with(
            4,
            &[
                geob_frame(
                    4,
                    "Serato Markers_",
                    &fixture("markers_/hotcue-positions-00m00s0-03m38s4-01m00s0-00m00s1-00m01s0.octet-stream"),
                ),
                geob_frame(4, "CuePoints", &cue_points),
            ],
            0,
        ),
    );
    assert_eq!(payload.cues.len(), 5);
    assert!(payload
        .cues
        .iter()
        .all(|cue| cue.label.is_none() && cue.color_rgb.is_none()));
}

#[test]
fn mik_key_fallback_is_independent_of_markers() {
    let markers2 = markers2_payload(&[("COLOR", color_record([0xFF, 0xFF, 0xFF]))]);
    let payload = payload_of(
        "mik-key.mp3",
        &tag_with(
            4,
            &[
                geob_frame(4, "Serato Markers2", &markers2),
                geob_frame(4, "Key", &key_body("5A")),
            ],
            0,
        ),
    );
    assert_eq!(payload.mik_key.as_deref(), Some("5A"));
    assert!(payload.cues.is_empty());
}

#[test]
fn malformed_mik_payloads_are_rejected() {
    let cases: Vec<(&str, Vec<u8>)> = vec![
        (
            "wrong-source",
            mik_body(serde_json::json!({"key": "5A", "source": "other"})),
        ),
        ("bad-base64", b"@@@@".to_vec()),
        ("bad-json", b"eyJub3QiOg==".to_vec()),
        (
            "empty-key",
            mik_body(serde_json::json!({"key": "  ", "source": "mixedinkey"})),
        ),
    ];
    for (name, body) in cases {
        let payload = payload_of(&format!("{name}.mp3"), &single_geob("Key", &body));
        assert_eq!(payload.mik_key, None, "{name}");
        assert_eq!(
            status_of(&payload, SeratoFrameKind::MikKey),
            FrameStatus::Invalid,
            "{name}"
        );
    }

    let cue_cases: Vec<(&str, Vec<u8>)> = vec![
        ("negative", cue_points_body(&[-5.0])),
        ("too-large", cue_points_body(&[f64::from(u32::MAX) + 10.0])),
        (
            "not-a-number",
            mik_body(serde_json::json!({"cues": [{"time": "510"}], "source": "mixedinkey"})),
        ),
        (
            "missing-time",
            mik_body(serde_json::json!({"cues": [{"name": "x"}], "source": "mixedinkey"})),
        ),
        (
            // Not representable as a finite f64: rejected, never rounded to a slot.
            "non-finite",
            B64.encode(br#"{"cues":[{"time":1e999}],"source":"mixedinkey"}"#)
                .into_bytes(),
        ),
    ];
    for (name, body) in cue_cases {
        let payload = payload_of(&format!("cue-{name}.mp3"), &single_geob("CuePoints", &body));
        assert!(payload.cues.is_empty(), "{name}");
        assert_eq!(
            status_of(&payload, SeratoFrameKind::MikCuePoints),
            FrameStatus::Invalid,
            "{name}"
        );
    }

    // Entries beyond the eighth are ignored; the first eight still import.
    let times: Vec<f64> = (0..10).map(|index| f64::from(index) * 1_000.0).collect();
    let payload = payload_of(
        "nine-cues.mp3",
        &tag_with(
            4,
            &[geob_frame(4, "CuePoints", &cue_points_body(&times))],
            0,
        ),
    );
    assert_eq!(payload.cues.len(), 8);
    assert_eq!(payload.cues[7].position_ms, 7_000);
}

#[test]
fn positional_json_is_not_accepted_as_an_object() {
    // `cues` written as positional arrays instead of objects.
    let raw = B64
        .encode(br#"{"source":"mixedinkey","cues":[[1234,"X"]]}"#)
        .into_bytes();
    let payload = payload_of("positional-cues.mp3", &single_geob("CuePoints", &raw));
    assert!(payload.cues.is_empty());
    assert_eq!(
        status_of(&payload, SeratoFrameKind::MikCuePoints),
        FrameStatus::Invalid
    );

    // A `Key` frame replaced wholesale by a positional array.
    let raw = B64.encode(br#"["mixedinkey","5A",null]"#).into_bytes();
    let payload = payload_of("positional-key.mp3", &single_geob("Key", &raw));
    assert_eq!(payload.mik_key, None);
    assert_eq!(
        status_of(&payload, SeratoFrameKind::MikKey),
        FrameStatus::Invalid
    );
}

#[test]
fn mik_time_rounds_to_the_nearest_millisecond() {
    let mut body = mik_json(serde_json::json!({
        "cues": [{"time": 510.4}, {"time": 12661.6, "name": "Drop"}],
        "source": "mixedinkey",
        "algorithm": 14
    }));
    body.push(0);
    let payload = payload_of("rounding.mp3", &single_geob("CuePoints", &body));
    assert_eq!(payload.cues[0].position_ms, 510);
    assert_eq!(payload.cues[0].label, None);
    assert_eq!(payload.cues[1].position_ms, 12_662);
    assert_eq!(payload.cues[1].label.as_deref(), Some("Drop"));
    assert_eq!(payload.cues[1].color_rgb, None);
}

// ---------------------------------------------------------------------------
// Containers and ID3 structure
// ---------------------------------------------------------------------------

fn carrier_mp3(tag: &[u8]) -> Vec<u8> {
    let carrier = fixture("carriers/empty.mp3");
    assert_eq!(carrier.len(), 2506, "pinned silent carrier");
    assert!(!carrier.starts_with(b"ID3"), "carrier is MPEG frames only");
    let mut out = tag.to_vec();
    out.extend_from_slice(&carrier);
    out
}

#[test]
fn mp3_carrier_with_prepended_tag_decodes() {
    let tag = tag_with(
        4,
        &[geob_frame(
            4,
            "Serato Markers2",
            &fixture("markers2/hotcue-colors.octet-stream"),
        )],
        0,
    );
    let payload = payload_of("carrier.mp3", &carrier_mp3(&tag));
    assert!(payload.scan_complete);
    assert_eq!(payload.cues.len(), 8);
    assert_eq!(payload.cues[3].color_rgb, Some(0xCC_CC00));
}

#[test]
fn wav_container_reads_the_id3_chunk_across_odd_chunks() {
    let wav = wav_with(&[
        (
            b"fmt ",
            b"\x01\x00\x02\x00\x44\xac\x00\x00\x10\xb1\x02\x00\x04\x00\x10\x00",
        ),
        (b"junk", b"\x01\x02\x03"),
        (b"id3 ", &tea_leaves()),
        (b"data", b"\x00\x00\x00\x00"),
    ]);
    let payload = payload_of("tagged.wav", &wav);
    assert!(payload.scan_complete);
    assert_eq!(payload.cues.len(), 8);
    assert_eq!(payload.mik_key.as_deref(), Some("5A"));
}

#[test]
fn aiff_and_aifc_containers_read_the_id3_chunk() {
    for form in [b"AIFF", b"AIFC"] {
        let aiff = aiff_with(
            form,
            &[
                (b"COMM", b"\x00\x01\x00\x00\x00\x00\x00\x0a\x40\x0e\xac\x44"),
                (b"SSND", b"\x00\x00\x00\x00\x00\x00\x00\x00"),
                (b"ID3 ", &tea_leaves()),
            ],
        );
        let payload = payload_of("tagged.aiff", &aiff);
        assert!(payload.scan_complete, "{}", String::from_utf8_lossy(form));
        assert_eq!(payload.cues.len(), 8);
        assert_eq!(payload.beatgrid.expect("grid").markers.len(), 1);
    }
}

#[test]
fn containers_without_a_metadata_chunk_have_no_auxiliary_data() {
    let wav = wav_with(&[(b"data", b"\x00\x00\x00\x00")]);
    let payload = payload_of("plain.wav", &wav);
    assert!(payload.scan_complete);
    assert!(payload.frames.is_empty());
    assert_eq!(
        payload,
        SeratoPayload {
            container: Some(SeratoContainer::Wav),
            ..SeratoPayload::default()
        }
    );

    let aiff = aiff_with(b"AIFF", &[(b"SSND", b"\x00\x00\x00\x00\x00\x00\x00\x00")]);
    assert_eq!(
        payload_of("plain.aiff", &aiff),
        SeratoPayload {
            container: Some(SeratoContainer::Aiff),
            ..SeratoPayload::default()
        }
    );
}

#[test]
fn unsupported_containers_have_no_auxiliary_data() {
    let mut ogg = b"OggS".to_vec();
    ogg.resize(128, 0);
    assert_eq!(payload_of("track.ogg", &ogg), SeratoPayload::default());

    let mut aac = vec![0xFF, 0xF1, 0x50, 0x80];
    aac.resize(128, 0);
    assert_eq!(payload_of("track.aac", &aac), SeratoPayload::default());

    assert_eq!(payload_of("empty.bin", b""), SeratoPayload::default());
}

#[test]
fn recognised_but_unreadable_flac_and_mp4_are_incomplete_not_unsupported() {
    let mut flac = b"fLaC".to_vec();
    flac.resize(64, 0);
    let payload = payload_of("truncated.flac", &flac);
    assert_eq!(payload.container, Some(SeratoContainer::Flac));
    assert!(!payload.scan_complete);
    assert!(payload.frames.is_empty());

    let mut m4a = vec![0, 0, 0, 0x20];
    m4a.extend_from_slice(b"ftypM4A ");
    m4a.resize(64, 0);
    let payload = payload_of("truncated.m4a", &m4a);
    assert_eq!(payload.container, Some(SeratoContainer::Mp4));
    assert!(!payload.scan_complete);
    assert!(payload.frames.is_empty());
}

fn assert_cues_match_reference(payload: &SeratoPayload, reference: &refs::RefMarkers2) {
    assert_eq!(payload.cues.len(), reference.cues.len());
    for (cue, expected) in payload.cues.iter().zip(&reference.cues) {
        assert_eq!(cue.slot, expected.slot);
        assert_eq!(cue.position_ms, expected.position_ms);
        assert_eq!(
            cue.color_rgb,
            Some(
                (u32::from(expected.rgb.0) << 16)
                    | (u32::from(expected.rgb.1) << 8)
                    | u32::from(expected.rgb.2)
            )
        );
        let label = if expected.label.is_empty() {
            None
        } else {
            Some(expected.label.as_str())
        };
        assert_eq!(cue.label.as_deref(), label);
    }
}

fn assert_loops_match_reference(payload: &SeratoPayload, reference: &refs::RefMarkers2) {
    assert_eq!(payload.loops.len(), reference.loops.len());
    for (saved, expected) in payload.loops.iter().zip(&reference.loops) {
        assert_eq!(saved.slot, expected.slot);
        assert_eq!(saved.in_ms, expected.in_ms);
        assert_eq!(saved.out_ms, expected.out_ms);
        assert_eq!(saved.color_rgb, Some(expected.argb & 0x00FF_FFFF));
        let label = if expected.label.is_empty() {
            None
        } else {
            Some(expected.label.as_str())
        };
        assert_eq!(saved.label.as_deref(), label);
    }
}

fn assert_grid_matches_reference(payload: &SeratoPayload, reference: &refs::RefGrid) {
    let grid = payload.beatgrid.as_ref().expect("decoded beat grid");
    assert_eq!(grid.markers.len(), reference.markers.len());
    for (marker, (position, value)) in grid.markers.iter().zip(&reference.markers) {
        match marker {
            SeratoGridMarker::NonTerminal {
                position_seconds,
                beats_to_next,
            } => {
                assert_eq!(*position_seconds, f64::from(*position));
                assert_eq!(*beats_to_next, *value as u32);
            }
            SeratoGridMarker::Terminal {
                position_seconds,
                bpm,
            } => {
                assert_eq!(*position_seconds, f64::from(*position));
                assert_eq!(*bpm, f64::from(*value));
            }
        }
    }
}

/// Raw stored value of a FLAC comment key, read independently of production.
fn flac_value(file: &[u8], key: &str) -> Vec<u8> {
    refs::flac_comments(file)
        .into_iter()
        .find(|(candidate, _)| candidate == key)
        .map(|(_, value)| value)
        .expect("fixture comment")
}

/// Raw stored value of an MP4 `com.serato.dj` freeform atom, read independently.
fn mp4_value(file: &[u8], name: &str) -> Vec<u8> {
    refs::mp4_freeforms(file)
        .into_iter()
        .find(|(mean, candidate, _)| mean == "com.serato.dj" && candidate == name)
        .map(|(_, _, value)| value)
        .expect("fixture atom")
}

#[test]
fn flac_markers2_and_beatgrid_fixtures_decode_exactly() {
    let markers2_stored = fixture("flac/markers2/hocues-and-loops.octet-stream");
    let beatgrid_stored = fixture("flac/beatgrid/analyzed.octet-stream");
    let file = flac_with(&[
        ("SERATO_MARKERS_V2", &markers2_stored),
        ("SERATO_BEATGRID", &beatgrid_stored),
    ]);
    let payload = payload_of("serato.flac", &file);

    assert_eq!(flac_value(&file, "SERATO_MARKERS_V2"), markers2_stored);
    assert_eq!(flac_value(&file, "SERATO_BEATGRID"), beatgrid_stored);
    assert_eq!(payload.container, Some(SeratoContainer::Flac));
    assert!(payload.scan_complete);
    assert_eq!(payload.frames.len(), 2);
    assert_eq!(payload.frames[0].kind, SeratoFrameKind::Markers2);
    assert_eq!(payload.frames[0].status, FrameStatus::Valid);
    assert_eq!(
        payload.frames[0].stored.as_deref(),
        Some(markers2_stored.as_slice()),
        "the exact Vorbis-comment value stays available"
    );
    assert_eq!(payload.frames[1].kind, SeratoFrameKind::BeatGrid);
    assert_eq!(payload.frames[1].status, FrameStatus::Valid);
    assert_eq!(
        payload.frames[1].stored.as_deref(),
        Some(beatgrid_stored.as_slice())
    );

    assert_eq!(
        payload
            .cues
            .iter()
            .map(|cue| (
                cue.slot,
                cue.position_ms,
                cue.color_rgb.unwrap(),
                cue.label.as_deref()
            ))
            .collect::<Vec<_>>(),
        vec![
            (0, 0, 0xCC0000, Some("Start of Track")),
            (1, 254, 0xCC8800, None),
            (3, 21_124, 0xCCCC00, None),
            (5, 125_472, 0xCC00CC, None),
            (7, 213_391, 0x8800CC, Some("End of Track")),
        ]
    );
    assert_eq!(
        payload
            .loops
            .iter()
            .map(|saved| (
                saved.slot,
                saved.in_ms,
                saved.out_ms,
                saved.color_rgb.unwrap(),
                saved.label.as_deref()
            ))
            .collect::<Vec<_>>(),
        vec![
            (0, 142_167, 146_341, 0x27AAE1, None),
            (2, 92_080, 100_428, 0x27AAE1, Some("Electric Guitar")),
            (3, 254, 2_341, 0x27AAE1, Some("Locked ILoop")),
        ]
    );
    assert_eq!(payload.color_rgb, Some(0x00FF_FFFF));
    assert_eq!(payload.bpm_locked, Some(false));

    let logical = refs::carrier_payload(&markers2_stored, "Serato Markers2").unwrap();
    assert_cues_match_reference(&payload, &refs::markers2(&logical));
    assert_loops_match_reference(&payload, &refs::markers2(&logical));
    let logical = refs::carrier_payload(&beatgrid_stored, "Serato BeatGrid").unwrap();
    assert_grid_matches_reference(&payload, &refs::beatgrid(&logical).unwrap());

    let grid = payload.beatgrid.unwrap();
    assert!(matches!(
        grid.markers.as_slice(),
        [SeratoGridMarker::Terminal { position_seconds, bpm }]
            if *position_seconds == f64::from(f32::from_bits(0x3E82_7CC9)) && *bpm == 115.0
    ));
}

#[test]
fn id3v2_prefixed_flac_reads_its_serato_frames() {
    let markers2_stored = fixture("flac/markers2/hocues-and-loops.octet-stream");
    let beatgrid_stored = fixture("flac/beatgrid/analyzed.octet-stream");
    let flac = flac_with(&[
        ("SERATO_MARKERS_V2", &markers2_stored),
        ("SERATO_BEATGRID", &beatgrid_stored),
    ]);

    let mut title = vec![3u8]; // UTF-8
    title.extend_from_slice(b"Old Title");
    let mut prefixed = tag_with(4, &[frame(4, b"TIT2", 0, &title)], 0);
    prefixed.extend_from_slice(&flac);
    let payload = payload_of("prefixed.flac", &prefixed);

    assert_eq!(
        payload.container,
        Some(SeratoContainer::Flac),
        "an ID3 prefix must not be mistaken for an MP3 tag"
    );
    assert!(payload.scan_complete);
    assert_eq!(
        payload
            .frames
            .iter()
            .map(|frame| (frame.kind, frame.status))
            .collect::<Vec<_>>(),
        vec![
            (SeratoFrameKind::Markers2, FrameStatus::Valid),
            (SeratoFrameKind::BeatGrid, FrameStatus::Valid),
        ]
    );
    assert_eq!(
        payload.frames[0].stored.as_deref(),
        Some(markers2_stored.as_slice())
    );
    assert_eq!(
        payload.frames[1].stored.as_deref(),
        Some(beatgrid_stored.as_slice())
    );
    assert_eq!(payload.cues.len(), 5);
    assert_eq!(payload.loops.len(), 3);
    assert!(matches!(
        payload.beatgrid.map(|grid| grid.markers),
        Some(markers)
            if matches!(markers.last(), Some(SeratoGridMarker::Terminal { bpm, .. }) if *bpm == 115.0)
    ));
}

#[test]
fn mp4_markers2_legacy_and_beatgrid_fixtures_decode_exactly() {
    let markers2_stored = fixture("mp4/markers2/hotcues-and-loops.octet-stream");
    let legacy_stored = fixture("mp4/markers_/hotcues-and-loops.octet-stream");
    let beatgrid_stored = fixture("mp4/beatgrid/analyzed.octet-stream");
    let file = mp4_with(&[
        ("markersv2", &markers2_stored),
        ("markers", &legacy_stored),
        ("beatgrid", &beatgrid_stored),
    ]);
    let payload = payload_of("serato.m4a", &file);

    assert_eq!(mp4_value(&file, "markersv2"), markers2_stored);
    assert_eq!(mp4_value(&file, "markers"), legacy_stored);
    assert_eq!(mp4_value(&file, "beatgrid"), beatgrid_stored);
    assert_eq!(payload.container, Some(SeratoContainer::Mp4));
    assert!(payload.scan_complete);
    assert_eq!(
        payload
            .frames
            .iter()
            .map(|frame| (frame.kind, frame.status))
            .collect::<Vec<_>>(),
        vec![
            (SeratoFrameKind::Markers2, FrameStatus::Valid),
            (SeratoFrameKind::MarkersLegacy, FrameStatus::Valid),
            (SeratoFrameKind::BeatGrid, FrameStatus::Valid),
        ]
    );
    assert_eq!(
        payload.frames[0].stored.as_deref(),
        Some(markers2_stored.as_slice())
    );
    assert_eq!(
        payload.frames[1].stored.as_deref(),
        Some(legacy_stored.as_slice())
    );
    assert_eq!(
        payload.frames[2].stored.as_deref(),
        Some(beatgrid_stored.as_slice())
    );

    // The 19-byte legacy entries carry the same positions as the Markers2
    // slots; names and colours still come from Markers2.
    assert_eq!(
        payload
            .cues
            .iter()
            .map(|cue| (
                cue.slot,
                cue.position_ms,
                cue.color_rgb.unwrap(),
                cue.label.as_deref()
            ))
            .collect::<Vec<_>>(),
        vec![
            (0, 254, 0xCC0000, Some("Start")),
            (1, 21_124, 0xCC8800, Some("After Intro")),
            (3, 125_472, 0xCCCC00, Some("Break")),
            (4, 158_863, 0x00CC00, None),
            (5, 58_689, 0xCC00CC, None),
            (7, 213_124, 0x8800CC, Some("End")),
        ]
    );
    assert_eq!(
        payload
            .loops
            .iter()
            .map(|saved| (
                saved.slot,
                saved.in_ms,
                saved.out_ms,
                saved.color_rgb.unwrap(),
                saved.label.as_deref()
            ))
            .collect::<Vec<_>>(),
        vec![
            (0, 254, 2_341, 0x27AAE1, None),
            (2, 100_428, 108_776, 0x27AAE1, Some("Electric Guitar")),
            (3, 75_385, 79_559, 0x27AAE1, Some("Locked loop")),
        ]
    );
    assert_eq!(payload.color_rgb, Some(0x00FF_FFFF));
    assert_eq!(payload.bpm_locked, Some(false));

    let logical = refs::carrier_payload(&markers2_stored, "Serato Markers2").unwrap();
    assert_cues_match_reference(&payload, &refs::markers2(&logical));
    assert_loops_match_reference(&payload, &refs::markers2(&logical));
    let logical = refs::carrier_payload(&legacy_stored, "Serato Markers_").unwrap();
    let reference = refs::legacy_mp4(&logical);
    assert_eq!(
        reference.cues[..5],
        [Some(254), Some(21_124), None, Some(125_472), Some(158_863)]
    );
    assert_eq!(
        reference.loops[..4],
        [
            Some((254, 2_341)),
            None,
            Some((100_428, 108_776)),
            Some((75_385, 79_559)),
        ]
    );
    let logical = refs::carrier_payload(&beatgrid_stored, "Serato BeatGrid").unwrap();
    assert_grid_matches_reference(&payload, &refs::beatgrid(&logical).unwrap());

    let grid = payload.beatgrid.unwrap();
    assert!(matches!(
        grid.markers.as_slice(),
        [SeratoGridMarker::Terminal { position_seconds, bpm }]
            if *position_seconds == f64::from(f32::from_bits(0x3E82_7CC9)) && *bpm == 115.0
    ));
}

#[test]
fn flac_and_mp4_track_colour_fixtures_decode() {
    let stored = fixture("flac/markers2/track-color-ff9999.octet-stream");
    let payload = payload_of("colour.flac", &flac_with(&[("SERATO_MARKERS_V2", &stored)]));
    assert_eq!(payload.container, Some(SeratoContainer::Flac));
    assert_eq!(payload.color_rgb, Some(0xFF_9999));
    // The vendored payload also carries `BPMLOCK=0`; keep that footprint
    // explicit so the colour-only fixture cannot hide a regression there.
    assert_eq!(payload.bpm_locked, Some(false));
    assert!(payload.cues.is_empty());
    assert!(payload.loops.is_empty());

    let stored = fixture("mp4/markers2/track-color-993333.octet-stream");
    let payload = payload_of("colour.m4a", &mp4_with(&[("markersv2", &stored)]));
    assert_eq!(payload.container, Some(SeratoContainer::Mp4));
    assert_eq!(payload.color_rgb, Some(0xFF_9999));
    assert_eq!(payload.bpm_locked, Some(false));
    assert!(payload.cues.is_empty());
    assert!(payload.loops.is_empty());
}

#[test]
fn absent_recognised_fields_are_empty_not_unsupported() {
    let flac = flac_with(&[("TITLE", b"a title")]);
    let payload = payload_of("plain.flac", &flac);
    assert_eq!(
        payload,
        SeratoPayload {
            container: Some(SeratoContainer::Flac),
            ..SeratoPayload::default()
        }
    );

    let mp4 = mp4_with(&[]);
    let payload = payload_of("plain.m4a", &mp4);
    assert_eq!(
        payload,
        SeratoPayload {
            container: Some(SeratoContainer::Mp4),
            ..SeratoPayload::default()
        }
    );
}

#[test]
fn cross_container_logical_values_match_the_id3_reader() {
    let markers2 = fixture("markers2/saved-loops.octet-stream");
    let grid = fixture("beatgrid/manual-beatgrid-changing-tempo.octet-stream");
    let id3 = carrier_mp3(&tag_with(
        4,
        &[
            geob_frame(4, "Serato Markers2", &markers2),
            geob_frame(4, "Serato BeatGrid", &grid),
        ],
        0,
    ));
    let reference = payload_of("reference.mp3", &id3);
    assert!(reference.scan_complete);

    let markers2_value = wrap72(&carrier_value("Serato Markers2", &markers2));
    let grid_value = wrap72(&carrier_value("Serato BeatGrid", &grid));
    let flac = flac_with(&[
        ("SERATO_MARKERS_V2", &markers2_value),
        ("SERATO_BEATGRID", &grid_value),
    ]);
    let from_flac = payload_of("reference.flac", &flac);
    assert_eq!(from_flac.container, Some(SeratoContainer::Flac));
    assert_eq!(from_flac.cues, reference.cues);
    assert_eq!(from_flac.loops, reference.loops);
    assert_eq!(from_flac.beatgrid, reference.beatgrid);
    assert_eq!(from_flac.color_rgb, reference.color_rgb);
    assert_eq!(from_flac.bpm_locked, reference.bpm_locked);

    let mp4 = mp4_with(&[("markersv2", &markers2_value), ("beatgrid", &grid_value)]);
    let from_mp4 = payload_of("reference.m4a", &mp4);
    assert_eq!(from_mp4.container, Some(SeratoContainer::Mp4));
    assert_eq!(from_mp4.cues, reference.cues);
    assert_eq!(from_mp4.loops, reference.loops);
    assert_eq!(from_mp4.beatgrid, reference.beatgrid);
    assert_eq!(from_mp4.color_rgb, reference.color_rgb);
    assert_eq!(from_mp4.bpm_locked, reference.bpm_locked);
}

#[test]
fn malformed_flac_values_are_invalid_and_do_not_hide_independent_fields() {
    let grid = fixture("flac/beatgrid/analyzed.octet-stream");
    let cases: [(&str, Vec<u8>); 3] = [
        ("not base64 %%%", b"not base64 %%%".to_vec()),
        (
            "wrong field prefix",
            carrier_value("Serato BeatGrid", &grid),
        ),
        (
            "truncated envelope",
            B64.encode(b"application/octet-stream\0\0Serato Markers2")
                .into_bytes(),
        ),
    ];
    for (case, value) in cases {
        let file = flac_with(&[("SERATO_MARKERS_V2", &value), ("SERATO_BEATGRID", &grid)]);
        let payload = payload_of("damaged.flac", &file);
        assert_eq!(payload.container, Some(SeratoContainer::Flac), "{case}");
        assert!(!payload.scan_complete, "{case}");
        assert_eq!(
            status_of(&payload, SeratoFrameKind::Markers2),
            FrameStatus::Invalid,
            "{case}"
        );
        assert_eq!(
            payload.frames[0].stored.as_deref(),
            Some(value.as_slice()),
            "the malformed stored value is retained: {case}"
        );
        assert_eq!(
            status_of(&payload, SeratoFrameKind::BeatGrid),
            FrameStatus::Valid,
            "the independent grid still decodes: {case}"
        );
        assert!(payload.cues.is_empty(), "{case}");
        assert!(payload.loops.is_empty(), "{case}");
        assert_eq!(payload.color_rgb, None, "{case}");
        assert_grid_matches_reference(
            &payload,
            &refs::beatgrid(&refs::carrier_payload(&grid, "Serato BeatGrid").unwrap()).unwrap(),
        );
    }
}

#[test]
fn malformed_mp4_values_are_invalid_and_do_not_hide_independent_fields() {
    let grid = fixture("mp4/beatgrid/analyzed.octet-stream");
    let id3_legacy = fixture("markers_/saved-loops.octet-stream");
    let cases: [(&str, Vec<u8>); 3] = [
        ("not base64 %%%", b"not base64 %%%".to_vec()),
        (
            "wrong field prefix",
            carrier_value("Serato Markers2", &grid),
        ),
        (
            "22-byte ID3 legacy layout in an MP4 atom",
            carrier_value("Serato Markers_", &id3_legacy),
        ),
    ];
    for (case, value) in cases {
        let file = mp4_with(&[
            ("markersv2", &value),
            ("markers", &value),
            ("beatgrid", &grid),
        ]);
        let payload = payload_of("damaged.m4a", &file);
        assert_eq!(payload.container, Some(SeratoContainer::Mp4), "{case}");
        assert!(!payload.scan_complete, "{case}");
        assert_eq!(
            status_of(&payload, SeratoFrameKind::Markers2),
            FrameStatus::Invalid,
            "{case}"
        );
        assert_eq!(
            payload.frames[0].stored.as_deref(),
            Some(value.as_slice()),
            "the malformed stored value is retained: {case}"
        );
        assert_eq!(
            status_of(&payload, SeratoFrameKind::MarkersLegacy),
            FrameStatus::Invalid,
            "{case}"
        );
        assert_eq!(
            payload.frames[1].stored.as_deref(),
            Some(value.as_slice()),
            "the malformed legacy stored value is retained: {case}"
        );
        assert_eq!(
            status_of(&payload, SeratoFrameKind::BeatGrid),
            FrameStatus::Valid,
            "the independent grid still decodes: {case}"
        );
        assert!(payload.cues.is_empty(), "{case}");
        assert!(payload.loops.is_empty(), "{case}");
        assert_grid_matches_reference(
            &payload,
            &refs::beatgrid(&refs::carrier_payload(&grid, "Serato BeatGrid").unwrap()).unwrap(),
        );
    }

    // The ID3 reader still expects 22-byte entries and must reject the MP4
    // 19-byte layout instead of decoding it as garbage.
    let mp4_legacy = fixture("mp4/markers_/hotcues-and-loops.octet-stream");
    let logical = refs::carrier_payload(&mp4_legacy, "Serato Markers_").unwrap();
    let payload = payload_of(
        "wrong-layout.mp3",
        &carrier_mp3(&single_geob("Serato Markers_", &logical)),
    );
    assert_eq!(
        status_of(&payload, SeratoFrameKind::MarkersLegacy),
        FrameStatus::Invalid
    );
    assert!(payload.cues.is_empty());
    assert!(payload.loops.is_empty());
}

#[test]
fn non_utf8_flac_values_are_invalid_and_keep_their_raw_bytes() {
    let markers2 = fixture("flac/markers2/hocues-and-loops.octet-stream");
    let mut value = carrier_value("Serato Markers2", &markers2);
    value.extend_from_slice(&[0xFF, 0xFE]); // not valid UTF-8, but still the stored carrier value
    let grid = fixture("flac/beatgrid/analyzed.octet-stream");
    let file = flac_with(&[("SERATO_MARKERS_V2", &value), ("SERATO_BEATGRID", &grid)]);
    let payload = payload_of("non-utf8.flac", &file);

    assert_eq!(payload.container, Some(SeratoContainer::Flac));
    assert!(!payload.scan_complete);
    assert_eq!(payload.frames.len(), 2);
    assert_eq!(payload.frames[0].kind, SeratoFrameKind::Markers2);
    assert_eq!(payload.frames[0].status, FrameStatus::Invalid);
    assert_eq!(
        payload.frames[0].stored.as_deref(),
        Some(value.as_slice()),
        "the exact non-UTF-8 bytes survive for write-back"
    );
    assert!(payload.cues.is_empty());
    assert!(payload.loops.is_empty());
    assert_eq!(
        status_of(&payload, SeratoFrameKind::BeatGrid),
        FrameStatus::Valid,
        "the independent grid still decodes"
    );
    assert_grid_matches_reference(
        &payload,
        &refs::beatgrid(&refs::carrier_payload(&grid, "Serato BeatGrid").unwrap()).unwrap(),
    );
}

#[test]
fn non_utf8_mp4_values_are_invalid_and_keep_their_raw_bytes() {
    let markers2 = fixture("mp4/markers2/hotcues-and-loops.octet-stream");
    let mut value = carrier_value("Serato Markers2", &markers2);
    value.extend_from_slice(&[0xFF, 0xFE]); // not valid UTF-8, but still the stored data payload
    let grid = fixture("mp4/beatgrid/analyzed.octet-stream");
    let file = mp4_with(&[("markersv2", &value), ("beatgrid", &grid)]);
    let payload = payload_of("non-utf8.m4a", &file);

    assert_eq!(payload.container, Some(SeratoContainer::Mp4));
    assert!(!payload.scan_complete);
    assert_eq!(payload.frames.len(), 2);
    assert_eq!(payload.frames[0].kind, SeratoFrameKind::Markers2);
    assert_eq!(payload.frames[0].status, FrameStatus::Invalid);
    assert_eq!(
        payload.frames[0].stored.as_deref(),
        Some(value.as_slice()),
        "the exact non-UTF-8 data bytes survive for write-back"
    );
    assert!(payload.cues.is_empty());
    assert!(payload.loops.is_empty());
    assert_eq!(
        status_of(&payload, SeratoFrameKind::BeatGrid),
        FrameStatus::Valid,
        "the independent grid still decodes"
    );
}

#[test]
fn mp4_wrong_data_type_is_invalid_and_incomplete() {
    let markers2 = fixture("mp4/markers2/hotcues-and-loops.octet-stream");
    let value = carrier_value("Serato Markers2", &markers2);
    let grid = fixture("mp4/beatgrid/analyzed.octet-stream");
    // Type 0 is a reserved type, not UTF-8 (type 1).
    let file = mp4_with_typed(&[("markersv2", &value, 0), ("beatgrid", &grid, 1)]);
    let payload = payload_of("wrong-type.m4a", &file);

    assert_eq!(payload.container, Some(SeratoContainer::Mp4));
    assert!(
        !payload.scan_complete,
        "a present atom with the wrong data type is malformed"
    );
    assert_eq!(payload.frames.len(), 2);
    assert_eq!(payload.frames[0].kind, SeratoFrameKind::Markers2);
    assert_eq!(payload.frames[0].status, FrameStatus::Invalid);
    assert_eq!(
        payload.frames[0].stored.as_deref(),
        Some(value.as_slice()),
        "the raw data payload is retained"
    );
    assert!(payload.cues.is_empty());
    assert_eq!(
        status_of(&payload, SeratoFrameKind::BeatGrid),
        FrameStatus::Valid
    );
}

#[test]
fn container_length_and_padding_errors_mark_the_scan_incomplete() {
    let tag = tag_with(
        4,
        &[geob_frame(
            4,
            "Serato Markers2",
            &fixture("markers2/hotcue-colors.octet-stream"),
        )],
        0,
    );

    // RIFF size claims more than the file holds.
    let mut wav = wav_with(&[(b"id3 ", &tag)]);
    let declared = wav.len() as u32 + 10;
    wav[4..8].copy_from_slice(&declared.to_le_bytes());
    let payload = payload_of("long-riff.wav", &wav);
    assert!(!payload.scan_complete);
    assert!(payload.cues.is_empty());

    // A chunk declares a size that runs past the declared form end.
    let mut wav = wav_with(&[(b"id3 ", &tag)]);
    let id3_offset = 12;
    wav[id3_offset + 4..id3_offset + 8].copy_from_slice(&(tag.len() as u32 + 4).to_le_bytes());
    let payload = payload_of("overrun.wav", &wav);
    assert!(!payload.scan_complete);
    assert!(payload.cues.is_empty());

    // FORM size beyond the file length.
    let mut aiff = aiff_with(b"AIFF", &[(b"ID3 ", &tag)]);
    let declared = aiff.len() as u32 + 10;
    aiff[4..8].copy_from_slice(&declared.to_be_bytes());
    assert!(!payload_of("long-form.aiff", &aiff).scan_complete);

    // A partial chunk header before the metadata chunk is malformed.
    let mut payload_bytes = vec![0u8; 5];
    payload_bytes.extend_from_slice(b"id3 ");
    payload_bytes.extend_from_slice(&(tag.len() as u32).to_le_bytes());
    payload_bytes.extend_from_slice(&tag);
    let mut wav = Vec::new();
    wav.extend_from_slice(b"RIFF");
    let declared = (payload_bytes.len() + 4) as u32;
    wav.extend_from_slice(&declared.to_le_bytes());
    wav.extend_from_slice(b"WAVE");
    wav.extend_from_slice(&payload_bytes);
    assert!(!payload_of("short-tail.wav", &wav).scan_complete);
}

#[test]
fn both_id3_versions_decode_frame_sizes() {
    let markers2 = fixture("markers2/hotcue-colors.octet-stream");
    for version in [3u8, 4u8] {
        let payload = payload_of(
            &format!("v{version}.mp3"),
            &tag_with(
                version,
                &[geob_frame(version, "Serato Markers2", &markers2)],
                16,
            ),
        );
        assert!(payload.scan_complete, "v{version}");
        assert_eq!(payload.cues.len(), 8, "v{version}");
    }
}

#[test]
fn extended_headers_are_skipped_in_both_versions() {
    let markers2 = fixture("markers2/hotcue-colors.octet-stream");

    // v2.3: size word excludes itself.
    let mut body = vec![0u8, 0, 0, 6, 0, 0, 0, 0, 0, 0];
    body.extend_from_slice(&geob_frame(3, "Serato Markers2", &markers2));
    let payload = payload_of("ext23.mp3", &id3_tag(3, 0x40, &body));
    assert!(payload.scan_complete);
    assert_eq!(payload.cues.len(), 8);

    // v2.4: syncsafe size includes itself.
    let mut body = vec![0u8, 0, 0, 6, 1, 0];
    body.extend_from_slice(&geob_frame(4, "Serato Markers2", &markers2));
    let payload = payload_of("ext24.mp3", &id3_tag(4, 0x40, &body));
    assert!(payload.scan_complete);
    assert_eq!(payload.cues.len(), 8);
}

#[test]
fn corrupt_extended_headers_are_incomplete_not_empty() {
    // v2.4 header claiming far more bytes than the tag holds.
    let mut body = Vec::new();
    body.extend_from_slice(&syncsafe_bytes(9_999));
    body.extend_from_slice(&[1, 0]);
    let payload = payload_of("ext-overrun.mp3", &id3_tag(4, 0x40, &body));
    assert!(!payload.scan_complete);
    assert!(payload.frames.is_empty());

    // v2.3 header shorter than the mandatory size word plus flags.
    let mut body = Vec::new();
    body.extend_from_slice(&2u32.to_be_bytes());
    body.extend_from_slice(&[0, 0]);
    let payload = payload_of("ext-too-small.mp3", &id3_tag(3, 0x40, &body));
    assert!(!payload.scan_complete);
    assert!(payload.frames.is_empty());
}

#[test]
fn excessive_container_chunk_counts_are_bounded() {
    let mut wav = Vec::new();
    wav.extend_from_slice(b"RIFF");
    let chunk_count = 70_000usize;
    let payload_len = chunk_count * 8;
    wav.extend_from_slice(&((payload_len + 4) as u32).to_le_bytes());
    wav.extend_from_slice(b"WAVE");
    for _ in 0..chunk_count {
        wav.extend_from_slice(b"junk");
        wav.extend_from_slice(&0u32.to_le_bytes());
    }
    assert_eq!(wav.len(), payload_len + 12);
    let payload = payload_of("chunk-flood.wav", &wav);
    assert!(
        !payload.scan_complete,
        "a chunk flood must not look like a tagless file"
    );
    assert!(payload.frames.is_empty());
}

/// A grid whose terminal BPM is `0x4CFF0000`, i.e. contains an `FF 00` pair.
fn grid_with_ff_pair() -> Vec<u8> {
    grid_payload(&[(1.0, f32::from_bits(0x4CFF_0000).to_bits())])
}

#[test]
fn id3v23_tag_unsynchronisation_is_undone() {
    let logical_body = geob_frame(3, "Serato BeatGrid", &grid_with_ff_pair());
    let physical_body = unsynchronise(&logical_body);
    assert_ne!(physical_body, logical_body, "vector must exercise `FF 00`");

    let payload = payload_of("unsync23.mp3", &id3_tag(3, 0x80, &physical_body));
    assert!(payload.scan_complete);
    let grid = payload.beatgrid.expect("grid");
    assert_eq!(
        grid.markers[0],
        SeratoGridMarker::Terminal {
            position_seconds: 1.0,
            bpm: f64::from(f32::from_bits(0x4CFF_0000)),
        }
    );
}

#[test]
fn id3v24_frame_unsynchronisation_is_undone_exactly_once() {
    let logical_data = geob_body(0, "Serato BeatGrid", &grid_with_ff_pair());
    let physical_data = unsynchronise(&logical_data);
    assert!(physical_data.len() > logical_data.len());

    let payload = payload_of(
        "unsync24.mp3",
        &tag_with(4, &[frame(4, b"GEOB", 0x0002, &physical_data)], 0),
    );
    assert!(payload.scan_complete);
    let grid = payload.beatgrid.expect("grid");
    assert_eq!(
        grid.markers[0],
        SeratoGridMarker::Terminal {
            position_seconds: 1.0,
            bpm: f64::from(f32::from_bits(0x4CFF_0000)),
        }
    );

    // A v2.4 tag-level unsynchronisation flag applies to every frame.
    let mut body = frame(4, b"GEOB", 0, &physical_data);
    body.resize(body.len() + 32, 0);
    let payload = payload_of("unsync24-tag.mp3", &id3_tag(4, 0x80, &body));
    assert!(payload.scan_complete);
    assert_eq!(
        payload.beatgrid.expect("grid").markers[0],
        SeratoGridMarker::Terminal {
            position_seconds: 1.0,
            bpm: f64::from(f32::from_bits(0x4CFF_0000)),
        }
    );
}

#[test]
fn grouping_and_data_length_indicator_prefixes_are_skipped() {
    let markers2 = fixture("markers2/hotcue-colors.octet-stream");

    // v2.4: group id byte, then data length indicator.
    let mut data = vec![0x07u8];
    data.extend_from_slice(&syncsafe_bytes(
        geob_body(0, "Serato Markers2", &markers2).len(),
    ));
    data.extend_from_slice(&geob_body(0, "Serato Markers2", &markers2));
    let payload = payload_of(
        "dli.mp3",
        &tag_with(4, &[frame(4, b"GEOB", 0x0041, &data)], 0),
    );
    assert!(payload.scan_complete);
    assert_eq!(payload.cues.len(), 8);

    // v2.3: group id byte.
    let mut data = vec![0x07u8];
    data.extend_from_slice(&geob_body(0, "Serato Markers2", &markers2));
    let payload = payload_of(
        "group23.mp3",
        &tag_with(3, &[frame(3, b"GEOB", 0x0020, &data)], 0),
    );
    assert!(payload.scan_complete);
    assert_eq!(payload.cues.len(), 8);
}

#[test]
fn compressed_geob_frames_mark_the_scan_incomplete() {
    let markers2 = fixture("markers2/hotcue-colors.octet-stream");
    let mut data = vec![0u8, 0, 0, 0, 0]; // decompressed size prefix
    data.extend_from_slice(&geob_body(0, "Serato Markers2", &markers2));
    let payload = payload_of(
        "compressed.mp3",
        &tag_with(3, &[frame(3, b"GEOB", 0x0080, &data)], 0),
    );
    assert!(!payload.scan_complete);
    assert_eq!(
        payload,
        SeratoPayload {
            container: Some(SeratoContainer::Mp3),
            scan_complete: false,
            ..SeratoPayload::default()
        }
    );
}

#[test]
fn utf16_geob_descriptions_match() {
    let markers2 = fixture("markers2/tracklist-color.octet-stream");

    // Encoding 1 (BOM-qualified UTF-16): little-endian BOM.
    let payload = payload_of(
        "utf16le.mp3",
        &tag_with(
            4,
            &[frame(
                4,
                b"GEOB",
                0,
                &geob_body(1, "Serato Markers2", &markers2),
            )],
            0,
        ),
    );
    assert_eq!(payload.color_rgb, Some(0x99_FF99));

    // Encoding 1: big-endian BOM.
    let mut data = vec![1u8];
    data.extend_from_slice(b"application/octet-stream\0");
    data.extend_from_slice(&[0, 0]);
    data.extend_from_slice(&[0xFE, 0xFF]);
    for unit in "Serato Markers2".encode_utf16() {
        data.extend_from_slice(&unit.to_be_bytes());
    }
    data.extend_from_slice(&[0, 0]);
    data.extend_from_slice(&markers2);
    let payload = payload_of(
        "utf16be-bom.mp3",
        &tag_with(4, &[frame(4, b"GEOB", 0, &data)], 0),
    );
    assert_eq!(payload.color_rgb, Some(0x99_FF99));

    // Encoding 2: UTF-16BE without a BOM.
    let payload = payload_of(
        "utf16be.mp3",
        &tag_with(
            4,
            &[frame(
                4,
                b"GEOB",
                0,
                &geob_body(2, "Serato Markers2", &markers2),
            )],
            0,
        ),
    );
    assert_eq!(payload.color_rgb, Some(0x99_FF99));
}

#[test]
fn unknown_geob_descriptions_are_ignored() {
    let payload = payload_of(
        "unknown.mp3",
        &tag_with(
            4,
            &[
                geob_frame(4, "Serato Overview", &[0u8; 32]),
                geob_frame(4, "Energy", &mik_body(serde_json::json!({"energy": 8}))),
                geob_frame(4, "Key", &key_body("5A")),
            ],
            0,
        ),
    );
    assert_eq!(payload.frames.len(), 1);
    assert_eq!(payload.frames[0].kind, SeratoFrameKind::MikKey);
}

// ---------------------------------------------------------------------------
// Corruption, truncation and bounds
// ---------------------------------------------------------------------------

#[test]
fn truncated_files_never_panic_or_import_partial_data() {
    let tag = tea_leaves();
    for length in [
        0usize,
        1,
        3,
        9,
        10,
        11,
        20,
        64,
        200,
        700,
        1000,
        tag.len() - 1,
    ] {
        let payload = payload_of(&format!("truncated-{length}.mp3"), &tag[..length]);
        assert!(
            payload.cues.is_empty(),
            "length {length} must not decode cues"
        );
        assert!(payload.beatgrid.is_none(), "length {length}");
        assert_eq!(payload.mik_key, None, "length {length}");
        if length >= 3 {
            assert!(!payload.scan_complete, "length {length}");
        }
    }
}

#[test]
fn truncated_frames_mark_the_scan_incomplete() {
    let markers2 = fixture("markers2/hotcue-colors.octet-stream");
    let mut frames = geob_frame(4, "Serato Markers2", &markers2);
    // Frame size claims 20 bytes more than stored.
    let declared = u32::from_be_bytes([0, 0, 0, 0]);
    let _ = declared;
    let body_size_bytes = syncsafe_bytes(frames.len() - 10 + 20);
    frames[4..8].copy_from_slice(&body_size_bytes);
    let tag = tag_with(4, &[frames], 0);
    let payload = payload_of("truncated-frame.mp3", &tag);
    assert!(!payload.scan_complete);
    assert!(payload.cues.is_empty());
}

#[test]
fn corrupted_geob_content_marks_the_scan_incomplete() {
    // A GEOB frame whose description has no terminator cannot be classified.
    let data = vec![0u8, b'a', b'p', b'p'];
    let payload = payload_of(
        "bad-geob.mp3",
        &tag_with(4, &[frame(4, b"GEOB", 0, &data)], 0),
    );
    assert!(!payload.scan_complete);
    assert!(payload.frames.is_empty());
}

#[test]
fn corrupt_markers_and_grid_payloads_are_invalid_not_partial() {
    // Markers2: record length beyond the decoded data.
    let mut binary = vec![1u8, 1];
    binary.extend_from_slice(b"COLOR\0");
    binary.extend_from_slice(&uint32(40));
    binary.extend_from_slice(&[0, 1, 2, 3]);
    let markers2 = {
        let mut out = vec![1u8, 1];
        out.extend_from_slice(B64.encode(&binary).as_bytes());
        out
    };
    let payload = payload_of(
        "bad-markers2.mp3",
        &single_geob("Serato Markers2", &markers2),
    );
    assert_eq!(
        status_of(&payload, SeratoFrameKind::Markers2),
        FrameStatus::Invalid
    );
    assert!(payload.cues.is_empty());
    assert_eq!(payload.color_rgb, None);

    // Markers2: slot outside 0–7.
    let mut records = vec![("COLOR", color_record([0xFF, 0xFF, 0xFF]))];
    records.push(("CUE", cue_record(9, 1_000, [0, 0, 0], "bad")));
    let payload = payload_of(
        "bad-slot.mp3",
        &tag_with(
            4,
            &[geob_frame(
                4,
                "Serato Markers2",
                &markers2_payload(&records),
            )],
            0,
        ),
    );
    assert_eq!(
        status_of(&payload, SeratoFrameKind::Markers2),
        FrameStatus::Invalid
    );

    // Loop end before start.
    let mut records = vec![("COLOR", color_record([0xFF, 0xFF, 0xFF]))];
    records.push(("LOOP", loop_record(0, 2_000, 1_000, [0, 0, 0], 0, "")));
    let payload = payload_of(
        "bad-loop-bounds.mp3",
        &tag_with(
            4,
            &[geob_frame(
                4,
                "Serato Markers2",
                &markers2_payload(&records),
            )],
            0,
        ),
    );
    assert_eq!(
        status_of(&payload, SeratoFrameKind::Markers2),
        FrameStatus::Invalid
    );

    // Legacy markers: wrong entry count.
    let mut legacy = fixture("markers_/saved-loops.octet-stream");
    legacy[2..6].copy_from_slice(&uint32(13));
    let payload = payload_of(
        "bad-legacy-count.mp3",
        &single_geob("Serato Markers_", &legacy),
    );
    assert_eq!(
        status_of(&payload, SeratoFrameKind::MarkersLegacy),
        FrameStatus::Invalid
    );

    // Legacy markers: corrupt set/unset flag.
    let mut legacy = fixture("markers_/saved-loops.octet-stream");
    legacy[6] = 0x12;
    let payload = payload_of(
        "bad-legacy-flag.mp3",
        &single_geob("Serato Markers_", &legacy),
    );
    assert_eq!(
        status_of(&payload, SeratoFrameKind::MarkersLegacy),
        FrameStatus::Invalid
    );

    // Grid: excessive marker count.
    let mut grid = vec![1u8, 0];
    grid.extend_from_slice(&uint32(0x00FF_FFFF));
    let payload = payload_of("huge-grid.mp3", &single_geob("Serato BeatGrid", &grid));
    assert!(payload.beatgrid.is_none());
    assert_eq!(
        status_of(&payload, SeratoFrameKind::BeatGrid),
        FrameStatus::Invalid
    );
}

#[test]
fn excessive_claimed_sizes_are_bounded() {
    // Tag header claims 16 MiB + 1; the file is tiny.
    let mut tag = Vec::new();
    tag.extend_from_slice(b"ID3");
    tag.extend_from_slice(&[4, 0, 0]);
    tag.extend_from_slice(&[0x10, 0x00, 0x00, 0x01]);
    let payload = payload_of("huge-tag.mp3", &tag);
    assert!(!payload.scan_complete);
    assert!(payload.frames.is_empty());

    // A frame claims more bytes than its tag contains.
    let mut body = Vec::new();
    body.extend_from_slice(b"GEOB");
    body.extend_from_slice(&syncsafe_bytes(0x0FFF_FFFF));
    body.extend_from_slice(&[0, 0]);
    let payload = payload_of("huge-frame.mp3", &id3_tag(4, 0, &body));
    assert!(!payload.scan_complete);
    assert!(payload.frames.is_empty());

    // 1 mod 4 base64 that is not valid data at all.
    let payload = payload_of("bad-b64.mp3", &single_geob("Serato Markers2", b"\x01\x01A"));
    assert_eq!(
        status_of(&payload, SeratoFrameKind::Markers2),
        FrameStatus::Invalid
    );
}

#[test]
fn one_malformed_payload_does_not_discard_independent_kinds() {
    let payload = payload_of(
        "mixed-validity.mp3",
        &tag_with(
            4,
            &[
                geob_frame(4, "Serato Markers2", b"\x01\x01@@@"),
                geob_frame(
                    4,
                    "Serato BeatGrid",
                    &fixture("beatgrid/manual-beatgrid-changing-tempo.octet-stream"),
                ),
                geob_frame(4, "Key", &key_body("5A")),
            ],
            0,
        ),
    );
    assert!(payload.scan_complete);
    assert_eq!(
        status_of(&payload, SeratoFrameKind::Markers2),
        FrameStatus::Invalid
    );
    assert_eq!(payload.beatgrid.expect("grid").markers.len(), 8);
    assert_eq!(payload.mik_key.as_deref(), Some("5A"));
}

#[test]
fn duplicate_frames_are_retained_but_the_first_one_wins() {
    let first = markers2_payload(&[
        ("COLOR", color_record([0x11, 0x22, 0x33])),
        ("CUE", cue_record(0, 1_000, [0xAA, 0, 0], "first")),
    ]);
    let second = markers2_payload(&[
        ("COLOR", color_record([0x44, 0x55, 0x66])),
        ("CUE", cue_record(0, 2_000, [0xBB, 0, 0], "second")),
    ]);
    let payload = payload_of(
        "duplicates.mp3",
        &tag_with(
            4,
            &[
                geob_frame(4, "Serato Markers2", &first),
                geob_frame(4, "Serato Markers2", &second),
            ],
            0,
        ),
    );
    assert_eq!(payload.frames.len(), 2);
    assert_eq!(payload.color_rgb, Some(0x11_2233));
    assert_eq!(payload.cues[0].label.as_deref(), Some("first"));

    // The first occurrence controls parsing even when it is invalid.
    let payload = payload_of(
        "duplicates-invalid-first.mp3",
        &tag_with(
            4,
            &[
                geob_frame(4, "Serato Markers2", b"\x01\x01@@@"),
                geob_frame(4, "Serato Markers2", &second),
            ],
            0,
        ),
    );
    assert_eq!(payload.frames.len(), 2);
    assert_eq!(payload.frames[0].status, FrameStatus::Invalid);
    assert_eq!(payload.frames[1].status, FrameStatus::Valid);
    assert!(payload.cues.is_empty());
    assert_eq!(payload.color_rgb, None);
}

#[test]
fn excessive_markers2_record_counts_are_bounded() {
    let mut binary = vec![1u8, 1];
    for _ in 0..16_385 {
        binary.extend_from_slice(b"X\0");
        binary.extend_from_slice(&0u32.to_be_bytes());
    }
    binary.push(0);
    let mut markers2 = vec![1u8, 1];
    markers2.extend_from_slice(B64.encode(&binary).as_bytes());

    let payload = payload_of(
        "too-many-records.mp3",
        &single_geob("Serato Markers2", &markers2),
    );
    assert!(
        !payload.scan_complete,
        "a record bound must not masquerade as a complete scan"
    );
    assert_eq!(
        status_of(&payload, SeratoFrameKind::Markers2),
        FrameStatus::Invalid
    );
}

#[test]
fn reading_never_modifies_the_file() {
    let bytes = tea_leaves();
    let file = temp_file("untouched.mp3", &carrier_mp3(&bytes));
    let before = fs::read(&file.path).expect("read");
    let _ = file.read_payload();
    let _ = read_file_serato(Path::new(FIXTURES).join("tea-leaves.id3").as_path()).expect("read");
    let after = fs::read(&file.path).expect("read");
    assert_eq!(before, after);

    let flac = temp_file(
        "untouched.flac",
        &flac_with(&[
            (
                "SERATO_MARKERS_V2",
                &fixture("flac/markers2/hocues-and-loops.octet-stream"),
            ),
            (
                "SERATO_BEATGRID",
                &fixture("flac/beatgrid/analyzed.octet-stream"),
            ),
        ]),
    );
    let before = fs::read(&flac.path).expect("read");
    let _ = flac.read_payload();
    assert_eq!(fs::read(&flac.path).expect("read"), before);

    let mp4 = temp_file(
        "untouched.m4a",
        &mp4_with(&[
            (
                "markersv2",
                &fixture("mp4/markers2/hotcues-and-loops.octet-stream"),
            ),
            (
                "markers",
                &fixture("mp4/markers_/hotcues-and-loops.octet-stream"),
            ),
            ("beatgrid", &fixture("mp4/beatgrid/analyzed.octet-stream")),
        ]),
    );
    let before = fs::read(&mp4.path).expect("read");
    let _ = mp4.read_payload();
    assert_eq!(fs::read(&mp4.path).expect("read"), before);
}

#[test]
fn missing_files_are_reported_as_errors() {
    let missing = Path::new(FIXTURES).join("does-not-exist.mp3");
    assert!(read_file_serato(&missing).is_err());
}

// ---------------------------------------------------------------------------
// Write-back (verified by the independent decoder in `reference_decode`)
// ---------------------------------------------------------------------------

use crate::serato::reference_decode as refs;
use crate::tag_write::{
    inject_fault, write_track_payload, FaultPoint, FieldWrite, TagField, TrackTags,
};

/// A Markers2 frame that carries every record shape the writer must preserve.
fn writable_markers2() -> Vec<u8> {
    markers2_payload(&[
        ("CUE", cue_record(0, 1000, [0xAA, 0xBB, 0xCC], "Intro")),
        ("LOOP", loop_record(0, 1000, 2000, [1, 2, 3], 1, "Roll")),
        ("COLOR", color_record([0x11, 0x22, 0x33])),
        ("BPMLOCK", bpm_lock_record(true)),
        ("FLIP", vec![0xDE, 0xAD, 0xBE, 0xEF]),
    ])
}

fn write_snapshot(
    path: &Path,
    tags: &TrackTags,
    serato: &SeratoWriteSnapshot,
) -> anyhow::Result<crate::tag_write::PayloadWriteReport> {
    write_track_payload(path, tags, Some(serato))
}

fn markers2_of(bytes: &[u8]) -> refs::RefMarkers2 {
    refs::markers2(&refs::geob(bytes, "Serato Markers2").expect("Markers2 frame"))
}

fn legacy_of(bytes: &[u8]) -> refs::RefLegacy {
    refs::legacy(&refs::geob(bytes, "Serato Markers_").expect("legacy markers frame"))
}

#[test]
fn writing_cues_preserves_unowned_markers2_records() {
    let file = temp_file(
        "write-cues.mp3",
        &carrier_mp3(&single_geob("Serato Markers2", &writable_markers2())),
    );
    let before = markers2_of(&fs::read(&file.path).unwrap());

    let snapshot = SeratoWriteSnapshot {
        cues: Some(vec![
            SeratoCue {
                slot: 0,
                position_ms: 4321,
                label: Some("Drop".into()),
                color_rgb: Some(0x123456),
            },
            SeratoCue {
                slot: 3,
                position_ms: 9000,
                label: Some("Outro".into()),
                color_rgb: Some(0x00FF00),
            },
        ]),
        ..Default::default()
    };
    let report = write_snapshot(&file.path, &TrackTags::default(), &snapshot).unwrap();
    assert_eq!(
        report.serato_outcome(SeratoWriteKind::Cues),
        Some(FieldWrite::Written)
    );
    assert_eq!(
        report.serato_outcome(SeratoWriteKind::Loops),
        None,
        "an unrequested kind is not reported"
    );

    let bytes = fs::read(&file.path).unwrap();
    let after = markers2_of(&bytes);

    let cue0 = after.cues.iter().find(|cue| cue.slot == 0).unwrap();
    assert_eq!(cue0.position_ms, 4321);
    assert_eq!(cue0.rgb, (0x12, 0x34, 0x56));
    assert_eq!(cue0.label, "Drop");
    assert_eq!(
        cue0.reserved, before.cues[0].reserved,
        "reserved prefix bytes are preserved"
    );
    let cue3 = after.cues.iter().find(|cue| cue.slot == 3).unwrap();
    assert_eq!(cue3.position_ms, 9000);
    assert_eq!(cue3.label, "Outro");

    assert_eq!(
        after.loops, before.loops,
        "loop prefix/lock/colour preserved"
    );
    assert_eq!(after.color, Some(0x0011_2233));
    assert_eq!(after.bpm_lock, Some(true));
    assert_eq!(after.opaque, before.opaque, "FLIP and friends survive");
    assert_eq!(
        after.order,
        vec!["CUE", "LOOP", "COLOR", "BPMLOCK", "FLIP", "CUE"],
        "owned records keep their position; new slots are appended before the terminator"
    );

    let payload = file.read_payload();
    assert!(payload.scan_complete);
    assert_eq!(
        payload
            .cues
            .iter()
            .map(|cue| (cue.slot, cue.position_ms))
            .collect::<Vec<_>>(),
        vec![(0, 4321), (3, 9000)]
    );
}

#[test]
fn both_marker_descriptors_are_patched_from_one_snapshot() {
    let mut entries = empty_legacy();
    entries[0] = LegacyEntry {
        start: Some(1000),
        end: None,
        color: 0x0000FF,
    };
    entries[5 + 8] = LegacyEntry {
        start: Some(5000),
        end: Some(6000),
        color: 0x00FF00,
    };
    let tag = tag_with(
        4,
        &[
            geob_frame(4, "Serato Markers_", &legacy_payload(&entries)),
            geob_frame(4, "Serato Markers2", &writable_markers2()),
        ],
        0,
    );
    let file = temp_file("both-markers.mp3", &carrier_mp3(&tag));
    let before_legacy = legacy_of(&fs::read(&file.path).unwrap());

    let snapshot = SeratoWriteSnapshot {
        cues: Some(vec![SeratoCue {
            slot: 0,
            position_ms: 2000,
            label: Some("Intro".into()),
            color_rgb: Some(0xAA_BB_CC),
        }]),
        loops: Some(vec![SeratoLoop {
            slot: 0,
            in_ms: 1000,
            out_ms: 2000,
            label: Some("Roll".into()),
            color_rgb: Some(0x0001_0203),
        }]),
        ..Default::default()
    };
    let report = write_snapshot(&file.path, &TrackTags::default(), &snapshot).unwrap();
    assert_eq!(
        report.serato_outcome(SeratoWriteKind::Cues),
        Some(FieldWrite::Written)
    );
    assert_eq!(
        report.serato_outcome(SeratoWriteKind::Loops),
        Some(FieldWrite::Written)
    );

    let bytes = fs::read(&file.path).unwrap();
    let legacy = legacy_of(&bytes);
    assert_eq!(legacy.cues[0], Some(2000));
    assert_eq!(legacy.cues[1], None);
    assert_eq!(legacy.loops[0], Some((1000, 2000)));
    assert_eq!(legacy.loops[8], None, "deleted legacy-only loop is cleared");
    assert_eq!(
        legacy.footer_color, before_legacy.footer_color,
        "the legacy footer colour is not ours to rewrite"
    );
    assert_eq!(legacy.shadows[0][5..], before_legacy.shadows[0][5..]);
    assert_eq!(legacy.shadows[1], before_legacy.shadows[1]);
    assert_eq!(
        legacy.shadows[13][10..],
        before_legacy.shadows[13][10..],
        "only the cleared position words change; colour and reserved bytes survive"
    );

    let markers2 = markers2_of(&bytes);
    assert_eq!(
        markers2.cues[0].position_ms, 2000,
        "Markers2 follows the same snapshot"
    );
    assert!(
        markers2.loops.iter().all(|saved| saved.slot != 8),
        "legacy loop slot 8 is never squeezed into Markers2"
    );
    assert_eq!(markers2.loops[0].in_ms, 1000);
    assert_eq!(markers2.loops[0].out_ms, 2000);
}

#[test]
fn semantically_equal_state_never_rewrites_the_file() {
    // Same values, different envelope: wrapped base64 and trailing NUL padding.
    let mut binary = vec![1u8, 1];
    for (name, payload) in [
        ("CUE", cue_record(0, 1000, [0xAA, 0xBB, 0xCC], "Intro")),
        ("COLOR", color_record([0x11, 0x22, 0x33])),
    ] {
        binary.extend_from_slice(name.as_bytes());
        binary.push(0);
        binary.extend_from_slice(&uint32(payload.len() as u32));
        binary.extend_from_slice(&payload);
    }
    binary.push(0);
    let encoded = B64.encode(&binary);
    let mut wrapped = vec![1u8, 1];
    for chunk in encoded.as_bytes().chunks(24) {
        wrapped.extend_from_slice(chunk);
        wrapped.push(b'\n');
    }
    wrapped.extend_from_slice(&[0, 0, 0, 0]);

    let file = temp_file(
        "already-written.mp3",
        &carrier_mp3(&single_geob("Serato Markers2", &wrapped)),
    );
    let before = fs::read(&file.path).unwrap();
    let modified = fs::metadata(&file.path).unwrap().modified().unwrap();

    let snapshot = SeratoWriteSnapshot {
        cues: Some(vec![SeratoCue {
            slot: 0,
            position_ms: 1000,
            label: Some("Intro".into()),
            color_rgb: Some(0xAA_BB_CC),
        }]),
        colour: Some(Some(0x0011_2233)),
        ..Default::default()
    };
    let report = write_snapshot(&file.path, &TrackTags::default(), &snapshot).unwrap();
    assert!(!report.wrote(), "a semantic no-op writes nothing");
    assert_eq!(
        report.serato_outcome(SeratoWriteKind::Cues),
        Some(FieldWrite::Unchanged)
    );
    assert_eq!(
        report.serato_outcome(SeratoWriteKind::Colour),
        Some(FieldWrite::Unchanged)
    );
    assert_eq!(fs::read(&file.path).unwrap(), before, "bytes are untouched");
    assert_eq!(
        fs::metadata(&file.path).unwrap().modified().unwrap(),
        modified,
        "mtime is untouched"
    );
}

fn grid_snapshot(markers: Vec<SeratoGridMarker>) -> SeratoWriteSnapshot {
    SeratoWriteSnapshot {
        grid: Some(SeratoWriteGrid::Native(SeratoBeatGrid { markers })),
        ..Default::default()
    }
}

fn millisecond_grid_snapshot(markers: Vec<SeratoGridMarker>) -> SeratoWriteSnapshot {
    SeratoWriteSnapshot {
        grid: Some(SeratoWriteGrid::MillisecondAnchors(SeratoBeatGrid {
            markers,
        })),
        ..Default::default()
    }
}

fn write_grid_expect(
    file: &TempFile,
    snapshot: &SeratoWriteSnapshot,
    expected: FieldWrite,
) -> Vec<u8> {
    let report = write_snapshot(&file.path, &TrackTags::default(), snapshot).unwrap();
    assert_eq!(report.serato_outcome(SeratoWriteKind::Grid), Some(expected));
    fs::read(&file.path).unwrap()
}

#[test]
fn changing_tempo_grid_is_rebuilt_byte_for_byte() {
    let fixture = fixture("beatgrid/manual-beatgrid-changing-tempo.octet-stream");
    let expected = refs::beatgrid(&fixture).unwrap();
    let mut destination = grid_payload(&[(2.0, 120.0f32.to_bits())]);
    *destination.last_mut().unwrap() = expected.footer;
    let file = temp_file(
        "rebuild-tempo-map.mp3",
        &carrier_mp3(&single_geob("Serato BeatGrid", &destination)),
    );
    let snapshot = grid_snapshot(beatgrid::parse(&fixture).unwrap().markers);

    let bytes = write_grid_expect(&file, &snapshot, FieldWrite::Written);
    let payload = refs::geob(&bytes, "Serato BeatGrid").unwrap();
    let actual = refs::beatgrid(&payload).unwrap();
    assert_eq!(actual, expected);
    assert_eq!(actual.markers.len(), 8);
    assert_eq!(
        actual.markers[..7]
            .iter()
            .map(|(_, beats)| *beats as u32)
            .collect::<Vec<_>>(),
        [32, 40, 396, 8, 112, 96, 144]
    );
    assert_eq!(f64::from(actual.markers[7].1), 116.995_559_692_382_81);
    assert_eq!(actual.footer, *destination.last().unwrap());
    assert_eq!(payload, fixture);

    assert_eq!(
        write_grid_expect(&file, &snapshot, FieldWrite::Unchanged),
        bytes
    );
}

#[test]
fn a_tempo_edit_preserves_binary32_positions_at_rounding_boundaries() {
    let original = grid_payload(&[(0.5, 1), (1.0625, 120.0f32.to_bits())]);
    let file = temp_file(
        "rounded-grid.mp3",
        &carrier_mp3(&single_geob("Serato BeatGrid", &original)),
    );
    let snapshot = millisecond_grid_snapshot(vec![
        SeratoGridMarker::NonTerminal {
            position_seconds: 0.500,
            beats_to_next: 1,
        },
        SeratoGridMarker::Terminal {
            position_seconds: 1.063,
            bpm: 127.5,
        },
    ]);

    let bytes = write_grid_expect(&file, &snapshot, FieldWrite::Written);
    let payload = refs::geob(&bytes, "Serato BeatGrid").unwrap();
    let actual = refs::beatgrid(&payload).unwrap();
    assert_eq!(actual.markers, [(0.5, 1.0), (1.0625, 127.5)]);
    for offset in [6, 14] {
        assert_eq!(payload[offset..offset + 4], original[offset..offset + 4]);
    }
    assert_eq!(
        write_grid_expect(&file, &snapshot, FieldWrite::Unchanged),
        bytes
    );
}

#[test]
fn repeating_a_native_grid_write_is_stable_when_binary32_crosses_a_millisecond() {
    let original = grid_payload(&[(0.0, 120.0f32.to_bits())]);
    // Pass raw positions: rounding to binary32 crosses the millisecond bucket
    // that a database anchor would use, in either direction.
    for (first, last) in [(1.06249999, 1.0627), (1.00050001, 1.0006)] {
        let file = temp_file(
            "grid-rounding-boundary.mp3",
            &carrier_mp3(&single_geob("Serato BeatGrid", &original)),
        );
        let snapshot = grid_snapshot(vec![
            SeratoGridMarker::NonTerminal {
                position_seconds: first,
                beats_to_next: 1,
            },
            SeratoGridMarker::Terminal {
                position_seconds: last,
                bpm: 120.0,
            },
        ]);
        let bytes = write_grid_expect(&file, &snapshot, FieldWrite::Written);
        assert_eq!(
            write_grid_expect(&file, &snapshot, FieldWrite::Unchanged),
            bytes
        );
    }
}

#[test]
fn changing_the_grid_marker_count_preserves_matching_anchors() {
    use SeratoGridMarker::{NonTerminal, Terminal};

    let (first, last) = (0.50025f32, 4.25025f32);
    let original = grid_payload(&[(first, 3), (2.12525, 5), (last, 120.0f32.to_bits())]);
    let file = temp_file(
        "grid-marker-count.mp3",
        &carrier_mp3(&single_geob("Serato BeatGrid", &original)),
    );
    let start = NonTerminal {
        position_seconds: 0.5,
        beats_to_next: 2,
    };
    let end = Terminal {
        position_seconds: 4.25,
        bpm: 120.0,
    };
    for (markers, expected) in [
        (vec![start, end], vec![(first, 2.0), (last, 120.0)]),
        (
            vec![
                start,
                NonTerminal {
                    position_seconds: 1.5,
                    beats_to_next: 5,
                },
                end,
            ],
            vec![(first, 2.0), (1.5, 5.0), (last, 120.0)],
        ),
    ] {
        let snapshot = millisecond_grid_snapshot(markers);
        let bytes = write_grid_expect(&file, &snapshot, FieldWrite::Written);
        let payload = refs::geob(&bytes, "Serato BeatGrid").unwrap();
        assert_eq!(refs::beatgrid(&payload).unwrap().markers, expected);
        assert_eq!(
            write_grid_expect(&file, &snapshot, FieldWrite::Unchanged),
            bytes
        );
    }
}

#[test]
fn invalid_grid_markers_are_refused_before_writing() {
    use SeratoGridMarker::{NonTerminal, Terminal};

    let original = grid_payload(&[(0.0, 120.0f32.to_bits())]);
    let file = temp_file(
        "invalid-grid-edit.mp3",
        &carrier_mp3(&single_geob("Serato BeatGrid", &original)),
    );
    let bytes = fs::read(&file.path).unwrap();
    let terminal = Terminal {
        position_seconds: 2.0,
        bpm: 120.0,
    };
    for (case, markers) in [
        ("empty", vec![]),
        (
            "misplaced terminal",
            vec![
                Terminal {
                    position_seconds: 1.0,
                    bpm: 120.0,
                },
                terminal,
            ],
        ),
        (
            "zero beats",
            vec![
                NonTerminal {
                    position_seconds: 1.0,
                    beats_to_next: 0,
                },
                terminal,
            ],
        ),
        (
            "non-finite BPM",
            vec![Terminal {
                position_seconds: 1.0,
                bpm: f64::NAN,
            }],
        ),
        (
            "position collision",
            vec![
                NonTerminal {
                    position_seconds: 16_777_216.0,
                    beats_to_next: 1,
                },
                Terminal {
                    position_seconds: 16_777_216.25,
                    bpm: 120.0,
                },
            ],
        ),
    ] {
        assert!(
            write_snapshot(&file.path, &TrackTags::default(), &grid_snapshot(markers)).is_err(),
            "{case}"
        );
        assert_eq!(fs::read(&file.path).unwrap(), bytes, "{case}");
    }
}

#[test]
fn imported_grid_anchor_is_not_rewritten_because_the_db_rounds_it() {
    let position = 1.2345f32;
    let grid = grid_payload(&[(position, 128.0f32.to_bits())]);
    let file = temp_file(
        "grid-anchor.mp3",
        &carrier_mp3(&single_geob("Serato BeatGrid", &grid)),
    );
    let before = fs::read(&file.path).unwrap();

    let first_beat_ms = (f64::from(position) * 1000.0).round() as i64;
    let snapshot = millisecond_grid_snapshot(vec![SeratoGridMarker::Terminal {
        position_seconds: first_beat_ms as f64 / 1000.0,
        bpm: 128.0,
    }]);
    let report = write_snapshot(&file.path, &TrackTags::default(), &snapshot).unwrap();
    assert_eq!(
        report.serato_outcome(SeratoWriteKind::Grid),
        Some(FieldWrite::Unchanged),
        "the sub-millisecond wire anchor survives a rounded DB copy"
    );
    assert_eq!(fs::read(&file.path).unwrap(), before);
}

#[test]
fn variable_grid_is_replaced_by_one_terminal_marker_and_keeps_the_footer() {
    let grid = grid_payload(&[(0.0, 4u32), (2.0, 120.0f32.to_bits())]);
    let file = temp_file(
        "variable-grid.mp3",
        &carrier_mp3(&single_geob("Serato BeatGrid", &grid)),
    );
    let before = refs::beatgrid(&grid).unwrap();

    let snapshot = grid_snapshot(vec![SeratoGridMarker::Terminal {
        position_seconds: 0.25,
        bpm: 124.5,
    }]);
    let report = write_snapshot(&file.path, &TrackTags::default(), &snapshot).unwrap();
    assert_eq!(
        report.serato_outcome(SeratoWriteKind::Grid),
        Some(FieldWrite::Written)
    );

    let bytes = fs::read(&file.path).unwrap();
    let after = refs::beatgrid(&refs::geob(&bytes, "Serato BeatGrid").unwrap()).unwrap();
    assert_eq!(after.markers.len(), 1);
    assert_eq!(after.markers[0].0, 0.25f32);
    assert_eq!(after.markers[0].1, 124.5f32);
    assert_eq!(
        after.footer, before.footer,
        "the undocumented footer survives"
    );
}

#[test]
fn ordinary_fields_and_markers_land_in_one_replacement() {
    use std::os::unix::fs::MetadataExt;

    let tag = single_geob("Serato Markers2", &writable_markers2());
    let file = temp_file("combined.mp3", &carrier_mp3(&tag));
    let audio_before = fs::read(&file.path).unwrap()[tag.len()..].to_vec();
    let inode_before = fs::metadata(&file.path).unwrap().ino();

    let tags = TrackTags {
        bpm: Some(128.0),
        key: Some("Am".into()),
        ..TrackTags::default()
    };
    let snapshot = SeratoWriteSnapshot {
        cues: Some(vec![SeratoCue {
            slot: 1,
            position_ms: 5000,
            label: Some("Build".into()),
            color_rgb: Some(0x00_00FF),
        }]),
        ..Default::default()
    };
    let report = write_snapshot(&file.path, &tags, &snapshot).unwrap();
    assert!(report.wrote());
    assert!(report.track.outcome(TagField::Bpm).is_some());
    assert_eq!(
        report.serato_outcome(SeratoWriteKind::Cues),
        Some(FieldWrite::Written)
    );

    let bytes = fs::read(&file.path).unwrap();
    assert_ne!(
        fs::metadata(&file.path).unwrap().ino(),
        inode_before,
        "a real change replaces the file exactly once"
    );
    assert_eq!(
        &bytes[bytes.len() - audio_before.len()..],
        audio_before.as_slice(),
        "MPEG frames are untouched"
    );
    let markers2 = markers2_of(&bytes);
    let written = markers2
        .cues
        .iter()
        .find(|cue| cue.slot == 1)
        .expect("cue slot 1");
    assert_eq!(written.position_ms, 5000);
    assert_eq!(markers2.color, Some(0x0011_2233));

    let read = crate::read_file_tags(&file.path).unwrap();
    assert_eq!(read.bpm, Some(128.0));
    assert_eq!(read.key.as_deref(), Some("Am"));

    // A second identical call is a byte-identical no-op: no replacement.
    let inode_once = fs::metadata(&file.path).unwrap().ino();
    let second = write_snapshot(&file.path, &tags, &snapshot).unwrap();
    assert!(!second.wrote());
    assert_eq!(fs::read(&file.path).unwrap(), bytes);
    assert_eq!(fs::metadata(&file.path).unwrap().ino(), inode_once);
}

#[test]
fn missing_descriptor_is_refused_and_never_authored() {
    let file = temp_file("no-frames.mp3", &carrier_mp3(&tag_with(4, &[], 0)));
    let before = fs::read(&file.path).unwrap();

    let snapshot = SeratoWriteSnapshot {
        cues: Some(vec![SeratoCue {
            slot: 0,
            position_ms: 1000,
            label: None,
            color_rgb: Some(0xFFFFFF),
        }]),
        colour: Some(Some(0x0000FF)),
        ..Default::default()
    };
    let report = write_snapshot(&file.path, &TrackTags::default(), &snapshot).unwrap();
    assert!(!report.wrote());
    assert_eq!(
        report.serato_outcome(SeratoWriteKind::Cues),
        Some(FieldWrite::Refused)
    );
    assert_eq!(
        report.serato_outcome(SeratoWriteKind::Colour),
        Some(FieldWrite::Refused)
    );
    assert_eq!(fs::read(&file.path).unwrap(), before, "no frame is created");
    assert!(refs::geob_frames(&fs::read(&file.path).unwrap()).is_empty());
}

#[test]
fn a_refused_marker_target_still_writes_the_ordinary_fields() {
    let file = temp_file("ordinary-only.mp3", &carrier_mp3(&tag_with(4, &[], 0)));
    let snapshot = SeratoWriteSnapshot {
        cues: Some(vec![SeratoCue {
            slot: 0,
            position_ms: 1000,
            label: None,
            color_rgb: Some(0xFFFFFF),
        }]),
        ..Default::default()
    };
    let tags = TrackTags {
        bpm: Some(122.0),
        key: Some("Am".into()),
        ..TrackTags::default()
    };
    let report = write_snapshot(&file.path, &tags, &snapshot).unwrap();
    assert_eq!(
        report.serato_outcome(SeratoWriteKind::Cues),
        Some(FieldWrite::Refused)
    );
    assert!(report.track.wrote(), "the ordinary fields are independent");
    let read = crate::read_file_tags(&file.path).unwrap();
    assert_eq!(read.bpm, Some(122.0));
    assert_eq!(read.key.as_deref(), Some("Am"));
    assert!(refs::geob_frames(&fs::read(&file.path).unwrap()).is_empty());
}

#[test]
fn unsupported_carrier_reports_unsupported() {
    let snapshot = SeratoWriteSnapshot {
        cues: Some(Vec::new()),
        ..Default::default()
    };
    let plan = write::plan(&SeratoPayload::default(), &snapshot).unwrap();
    assert_eq!(
        plan.outcome(SeratoWriteKind::Cues),
        Some(FieldWrite::Unsupported)
    );
    assert!(plan.patches.is_empty());
}

#[test]
fn invalid_requests_are_refused_without_touching_the_file() {
    let file = temp_file(
        "invalid-loop.mp3",
        &carrier_mp3(&single_geob("Serato Markers2", &writable_markers2())),
    );
    let before = fs::read(&file.path).unwrap();
    let snapshot = SeratoWriteSnapshot {
        loops: Some(vec![SeratoLoop {
            slot: 1,
            in_ms: 2000,
            out_ms: 1000,
            label: None,
            color_rgb: None,
        }]),
        ..Default::default()
    };
    assert!(write_snapshot(&file.path, &TrackTags::default(), &snapshot).is_err());
    assert_eq!(fs::read(&file.path).unwrap(), before);

    let snapshot = SeratoWriteSnapshot {
        cues: Some(vec![SeratoCue {
            slot: 1,
            position_ms: 1000,
            label: Some("a\0b".into()),
            color_rgb: None,
        }]),
        ..Default::default()
    };
    assert!(write_snapshot(&file.path, &TrackTags::default(), &snapshot).is_err());
    assert_eq!(fs::read(&file.path).unwrap(), before);

    let snapshot = SeratoWriteSnapshot {
        cues: Some(vec![
            SeratoCue {
                slot: 1,
                position_ms: 1000,
                label: None,
                color_rgb: None,
            },
            SeratoCue {
                slot: 1,
                position_ms: 2000,
                label: None,
                color_rgb: None,
            },
        ]),
        ..Default::default()
    };
    assert!(write_snapshot(&file.path, &TrackTags::default(), &snapshot).is_err());
    assert_eq!(fs::read(&file.path).unwrap(), before);
}

#[test]
fn legacy_positions_that_do_not_fit_are_refused() {
    let mut entries = empty_legacy();
    entries[0] = LegacyEntry {
        start: Some(1000),
        end: None,
        color: 0,
    };
    let file = temp_file(
        "legacy-overflow.mp3",
        &carrier_mp3(&single_geob("Serato Markers_", &legacy_payload(&entries))),
    );
    let before = fs::read(&file.path).unwrap();

    let snapshot = SeratoWriteSnapshot {
        cues: Some(vec![SeratoCue {
            slot: 0,
            position_ms: 0x0100_0000,
            label: None,
            color_rgb: None,
        }]),
        ..Default::default()
    };
    assert!(
        write_snapshot(&file.path, &TrackTags::default(), &snapshot).is_err(),
        "a serato32 value cannot be wrapped"
    );
    assert_eq!(fs::read(&file.path).unwrap(), before);
}

#[test]
fn duplicated_descriptor_refuses_the_whole_call() {
    let tag = tag_with(
        4,
        &[
            geob_frame(4, "Serato Markers2", &writable_markers2()),
            geob_frame(4, "Serato Markers2", &writable_markers2()),
        ],
        0,
    );
    let file = temp_file("double-markers2.mp3", &carrier_mp3(&tag));
    let before = fs::read(&file.path).unwrap();

    let snapshot = SeratoWriteSnapshot {
        cues: Some(Vec::new()),
        ..Default::default()
    };
    assert!(write_snapshot(&file.path, &TrackTags::default(), &snapshot).is_err());
    assert_eq!(fs::read(&file.path).unwrap(), before);
}

#[test]
#[allow(clippy::permissions_set_readonly_false)]
fn unsafe_files_are_refused_instead_of_replacing_them() {
    let entry = |name: &str| {
        temp_file(
            name,
            &carrier_mp3(&single_geob("Serato Markers2", &writable_markers2())),
        )
    };
    let snapshot = SeratoWriteSnapshot {
        cues: Some(vec![SeratoCue {
            slot: 0,
            position_ms: 2000,
            label: None,
            color_rgb: Some(0x0000FF),
        }]),
        ..Default::default()
    };

    let target = entry("symlink-target.mp3");
    let link = target.path.with_file_name("symlink.mp3");
    std::os::unix::fs::symlink(&target.path, &link).unwrap();
    let before = fs::read(&target.path).unwrap();
    assert!(write_snapshot(&link, &TrackTags::default(), &snapshot).is_err());
    assert_eq!(fs::read(&target.path).unwrap(), before);

    let hard = entry("hard-linked.mp3");
    let second = hard.path.with_file_name("hard-link-2.mp3");
    fs::hard_link(&hard.path, &second).unwrap();
    let before = fs::read(&hard.path).unwrap();
    assert!(write_snapshot(&hard.path, &TrackTags::default(), &snapshot).is_err());
    assert_eq!(fs::read(&hard.path).unwrap(), before);

    let readonly = entry("read-only.mp3");
    let mut permissions = fs::metadata(&readonly.path).unwrap().permissions();
    permissions.set_readonly(true);
    fs::set_permissions(&readonly.path, permissions).unwrap();
    let before = fs::read(&readonly.path).unwrap();
    assert!(write_snapshot(&readonly.path, &TrackTags::default(), &snapshot).is_err());
    assert_eq!(fs::read(&readonly.path).unwrap(), before);
    let mut permissions = fs::metadata(&readonly.path).unwrap().permissions();
    permissions.set_readonly(false);
    fs::set_permissions(&readonly.path, permissions).unwrap();
}

#[test]
fn injected_failures_leave_the_original_and_no_temporary_file() {
    for point in [
        FaultPoint::AfterCopy,
        FaultPoint::AfterSave,
        FaultPoint::AfterSync,
        FaultPoint::AfterVerify,
        FaultPoint::BeforePersist,
    ] {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("fault.mp3");
        fs::write(
            &path,
            carrier_mp3(&single_geob("Serato Markers2", &writable_markers2())),
        )
        .unwrap();
        let before = fs::read(&path).unwrap();

        let snapshot = SeratoWriteSnapshot {
            cues: Some(vec![SeratoCue {
                slot: 0,
                position_ms: 2000,
                label: None,
                color_rgb: Some(0x0000FF),
            }]),
            ..Default::default()
        };
        inject_fault(Some(point));
        let result = write_snapshot(&path, &TrackTags::default(), &snapshot);
        inject_fault(None);

        assert!(result.is_err(), "{point:?} must fail the write");
        assert_eq!(fs::read(&path).unwrap(), before, "{point:?} keeps the file");
        let leftovers: Vec<_> = fs::read_dir(dir.path())
            .unwrap()
            .map(|entry| entry.unwrap().file_name())
            .filter(|name| name != "fault.mp3")
            .collect();
        assert!(
            leftovers.is_empty(),
            "{point:?} must not leak {leftovers:?}"
        );
    }
}

#[test]
fn wav_and_aiff_id3_carriers_are_written() {
    let tag = single_geob("Serato Markers2", &writable_markers2());
    let format = [
        1u8, 0, 2, 0, 0x44, 0xAC, 0, 0, 0x10, 0xB1, 2, 0, 4, 0, 16, 0,
    ];
    let silence = [0u8; 32];
    let wav_chunks: [(&[u8; 4], &[u8]); 3] =
        [(b"fmt ", &format), (b"data", &silence), (b"id3 ", &tag)];
    let wav = temp_file("write.wav", &wav_with(&wav_chunks));

    let comm = [
        0u8, 2, // channels
        0, 0, 0, 32, // sample frames
        0, 16, // sample size
        0x40, 0x0E, 0xAC, 0x44, 0, 0, 0, 0, 0, 0, // 44100 as an 80-bit float
    ];
    let sound = [0u8; 40];
    let aiff_chunks: [(&[u8; 4], &[u8]); 3] =
        [(b"COMM", &comm), (b"SSND", &sound), (b"ID3 ", &tag)];
    let aiff = temp_file("write.aiff", &aiff_with(b"AIFF", &aiff_chunks));

    let snapshot = SeratoWriteSnapshot {
        cues: Some(vec![SeratoCue {
            slot: 2,
            position_ms: 7000,
            label: Some("Wav".into()),
            color_rgb: Some(0x00_FF00),
        }]),
        ..Default::default()
    };
    for file in [&wav, &aiff] {
        let report = write_snapshot(&file.path, &TrackTags::default(), &snapshot)
            .unwrap_or_else(|err| panic!("{}: {err}", file.path.display()));
        assert_eq!(
            report.serato_outcome(SeratoWriteKind::Cues),
            Some(FieldWrite::Written)
        );
        let markers2 = markers2_of(&fs::read(&file.path).unwrap());
        assert_eq!(markers2.cues[0].slot, 2);
        assert_eq!(markers2.cues[0].position_ms, 7000);
    }
}

// ---------------------------------------------------------------------------
// FLAC and MP4 write-back through `write_track_payload`
// ---------------------------------------------------------------------------

/// A stored FLAC/MP4 carrier value: unpadded base64 of the shared envelope,
/// optionally wrapped at 72 characters like Serato's own values.
fn stored_carrier(field: &str, payload: &[u8], wrap: bool) -> Vec<u8> {
    let mut value = carrier_value(field, payload);
    while value.last() == Some(&b'=') {
        value.pop();
    }
    if wrap {
        wrap72(&value)
    } else {
        value
    }
}

/// The MP4 19-byte legacy `markers` payload: plain big-endian `u32` positions,
/// `0xFFFFFFFF` for unset, a fixed reserved span, RGB, a type byte and a lock.
fn legacy_payload_mp4(entries: &[LegacyEntry; 14]) -> Vec<u8> {
    let mut out = vec![2u8, 5];
    out.extend_from_slice(&uint32(14));
    for (index, entry) in entries.iter().enumerate() {
        let is_loop = index >= 5;
        out.extend_from_slice(&entry.start.unwrap_or(u32::MAX).to_be_bytes());
        let end = if is_loop {
            entry.end.unwrap_or(u32::MAX)
        } else {
            u32::MAX
        };
        out.extend_from_slice(&end.to_be_bytes());
        out.extend_from_slice(&[0x00, 0xFF, 0xFF, 0xFF, 0xFF, 0x00]);
        let rgb = entry.color & 0x00FF_FFFF;
        out.push((rgb >> 16) as u8);
        out.push((rgb >> 8) as u8);
        out.push(rgb as u8);
        // Serato's canonical type bytes: set cue 1, unset cue 0, loop 3 in
        // both states.
        out.push(if is_loop {
            3
        } else if entry.start.is_some() {
            1
        } else {
            0
        });
        out.push(0);
    }
    out.extend_from_slice(&[0x00, 0xFF, 0xFF, 0xFF]);
    out
}

/// A minimal MP4 whose `ilst` carries freeform atoms with arbitrary means and
/// names. Data type 1 is UTF-8; any other code is written verbatim.
fn mp4_with_freeforms(values: &[(&str, &str, &[u8], u32)]) -> Vec<u8> {
    let mut ftyp = Vec::new();
    ftyp.extend_from_slice(b"M4A ");
    ftyp.extend_from_slice(&0u32.to_be_bytes());
    ftyp.extend_from_slice(b"M4A ");
    ftyp.extend_from_slice(b"isom");
    ftyp.extend_from_slice(b"mp42");

    let mut ilst_body = Vec::new();
    for (mean, name, value, data_type) in values {
        let mut data = Vec::new();
        data.extend_from_slice(&data_type.to_be_bytes());
        data.extend_from_slice(&0u32.to_be_bytes()); // locale
        data.extend_from_slice(value);
        let mut freeform = Vec::new();
        freeform.extend_from_slice(&mp4_atom(
            b"mean",
            &[&[0u8; 4][..], mean.as_bytes()].concat(),
        ));
        freeform.extend_from_slice(&mp4_atom(
            b"name",
            &[&[0u8; 4][..], name.as_bytes()].concat(),
        ));
        freeform.extend_from_slice(&mp4_atom(b"data", &data));
        ilst_body.extend_from_slice(&mp4_atom(b"----", &freeform));
    }

    let ilst = mp4_atom(b"ilst", &ilst_body);
    let mut meta_body = Vec::new();
    meta_body.extend_from_slice(&0u32.to_be_bytes());
    meta_body.extend_from_slice(&ilst);
    let mut moov_body = Vec::new();
    moov_body.extend_from_slice(&mp4_atom(b"udta", &mp4_atom(b"meta", &meta_body)));

    let mut out = mp4_atom(b"ftyp", &ftyp);
    out.extend_from_slice(&mp4_atom(b"moov", &moov_body));
    out
}

fn mp4_freeform_value(file: &[u8], mean: &str, name: &str) -> Vec<u8> {
    refs::mp4_freeforms(file)
        .into_iter()
        .find(|(found_mean, found_name, _)| found_mean == mean && found_name == name)
        .map(|(_, _, value)| value)
        .unwrap_or_else(|| panic!("no {mean}:{name} freeform"))
}

/// Assert Serato's stored-value base64 rules: no padding and, when wrapped, a
/// linefeed after every full 72-character group and nowhere else.
fn assert_stored_value(value: &[u8], wrapped: bool) {
    let text = std::str::from_utf8(value).expect("base64 is ASCII");
    assert!(!text.contains('='), "padding must be chopped: {text:?}");
    if !wrapped {
        assert!(!text.contains('\n'), "unexpected linefeed: {text:?}");
        return;
    }
    let lines: Vec<&str> = text.split('\n').collect();
    for line in &lines[..lines.len() - 1] {
        assert_eq!(line.len(), 72, "every wrapped group is 72 chars");
    }
    assert!(lines.last().is_some_and(|line| line.len() <= 72));
}

fn flac_markers2_writable() -> Vec<u8> {
    markers2_payload(&[
        ("CUE", cue_record(0, 1000, [0xAA, 0xBB, 0xCC], "Intro")),
        ("CUE", cue_record(5, 5000, [0x11, 0x22, 0x33], "Late")),
        ("LOOP", loop_record(0, 1000, 2000, [1, 2, 3], 1, "Roll")),
        ("COLOR", color_record([0x11, 0x22, 0x33])),
        ("BPMLOCK", bpm_lock_record(true)),
        ("FLIP", vec![0xDE, 0xAD, 0xBE, 0xEF]),
    ])
}

fn mp4_markers2_writable() -> Vec<u8> {
    markers2_payload(&[
        ("CUE", cue_record(0, 1000, [0xAA, 0xBB, 0xCC], "Intro")),
        ("CUE", cue_record(1, 2000, [0xAA, 0xBB, 0xCC], "One")),
        ("CUE", cue_record(3, 3000, [0xAA, 0xBB, 0xCC], "Three")),
        ("CUE", cue_record(5, 5000, [0x11, 0x22, 0x33], "Five")),
        ("CUE", cue_record(7, 7000, [0x11, 0x22, 0x33], "Seven")),
        ("LOOP", loop_record(0, 1000, 2000, [1, 2, 3], 1, "Roll")),
        (
            "LOOP",
            loop_record(7, 3000, 4000, [4, 5, 6], 0, "SevenLoop"),
        ),
        ("COLOR", color_record([0x11, 0x22, 0x33])),
        ("BPMLOCK", bpm_lock_record(true)),
        ("FLIP", vec![0xDE, 0xAD, 0xBE, 0xEF]),
    ])
}

fn mp4_legacy_writable() -> Vec<u8> {
    let mut entries = empty_legacy();
    entries[0] = LegacyEntry {
        start: Some(1000),
        end: None,
        color: 0xAA_BB_CC,
    };
    entries[1] = LegacyEntry {
        start: Some(2000),
        end: None,
        color: 0x11_22_33,
    };
    entries[3] = LegacyEntry {
        start: Some(3000),
        end: None,
        color: 0x44_55_66,
    };
    entries[5] = LegacyEntry {
        start: Some(1000),
        end: Some(2000),
        color: 0x00_01_02,
    };
    entries[5 + 7] = LegacyEntry {
        start: Some(3000),
        end: Some(4000),
        color: 0x00_03_04,
    };
    entries[5 + 8] = LegacyEntry {
        start: Some(5000),
        end: Some(6000),
        color: 0x00_05_06,
    };
    legacy_payload_mp4(&entries)
}

fn flac_carrier(comments: &[(&str, Vec<u8>)]) -> Vec<u8> {
    let borrowed: Vec<(&str, &[u8])> = comments
        .iter()
        .map(|(key, value)| (*key, value.as_slice()))
        .collect();
    flac_with(&borrowed)
}

#[test]
fn flac_write_patches_markers2_and_beatgrid_with_vorbis_encoding() {
    let markers2 = flac_markers2_writable();
    let grid = grid_payload(&[(0.0, 4), (1.5, 128.0f32.to_bits())]);
    let file = temp_file(
        "combined.flac",
        &flac_carrier(&[
            (
                "SERATO_MARKERS_V2",
                stored_carrier("Serato Markers2", &markers2, true),
            ),
            (
                "SERATO_BEATGRID",
                stored_carrier("Serato BeatGrid", &grid, true),
            ),
            ("UNRELATED", b"keep-me".to_vec()),
            ("SERATO_TRACK_ID", b"keep-me-serato".to_vec()),
        ]),
    );

    let snapshot = SeratoWriteSnapshot {
        cues: Some(vec![
            SeratoCue {
                slot: 0,
                position_ms: 4321,
                label: Some("Drop".into()),
                color_rgb: Some(0x12_34_56),
            },
            SeratoCue {
                slot: 5,
                position_ms: 9000,
                label: Some("Late".into()),
                color_rgb: Some(0x00_FF_00),
            },
        ]),
        loops: Some(vec![SeratoLoop {
            slot: 0,
            in_ms: 1500,
            out_ms: 2500,
            label: Some("Roll".into()),
            color_rgb: Some(0x00_11_22),
        }]),
        grid: Some(SeratoWriteGrid::Native(SeratoBeatGrid {
            markers: vec![
                SeratoGridMarker::NonTerminal {
                    position_seconds: 0.5,
                    beats_to_next: 4,
                },
                SeratoGridMarker::Terminal {
                    position_seconds: 2.0,
                    bpm: 129.0,
                },
            ],
        })),
        colour: Some(Some(0x00_99_33)),
    };
    let tags = TrackTags {
        title: Some("Night Drive".into()),
        bpm: Some(127.98),
        key: Some("F#m".into()),
        ..TrackTags::default()
    };
    let report = write_snapshot(&file.path, &tags, &snapshot).unwrap();
    assert!(report.wrote());
    for kind in SeratoWriteKind::ALL {
        assert_eq!(
            report.serato_outcome(kind),
            Some(FieldWrite::Written),
            "{kind:?}"
        );
    }

    let bytes = fs::read(&file.path).unwrap();
    let markers2_value = flac_value(&bytes, "SERATO_MARKERS_V2");
    let grid_value = flac_value(&bytes, "SERATO_BEATGRID");
    assert_stored_value(&markers2_value, true);
    assert_stored_value(&grid_value, true);
    assert_eq!(flac_value(&bytes, "UNRELATED"), b"keep-me");
    assert_eq!(
        flac_value(&bytes, "SERATO_TRACK_ID"),
        b"keep-me-serato",
        "an unknown Serato-prefixed Vorbis key survives"
    );

    let decoded_markers2 = refs::markers2(
        &refs::carrier_payload(&markers2_value, "Serato Markers2").expect("Markers2 envelope"),
    );
    assert_eq!(decoded_markers2.color, Some(0x00_99_33));
    assert_eq!(decoded_markers2.bpm_lock, Some(true));
    assert_eq!(decoded_markers2.opaque.len(), 1, "FLIP survives");
    let cue0 = decoded_markers2
        .cues
        .iter()
        .find(|cue| cue.slot == 0)
        .unwrap();
    assert_eq!(cue0.position_ms, 4321);
    assert_eq!(cue0.rgb, (0x12, 0x34, 0x56));
    let cue5 = decoded_markers2
        .cues
        .iter()
        .find(|cue| cue.slot == 5)
        .unwrap();
    assert_eq!(cue5.position_ms, 9000);
    assert_eq!(decoded_markers2.loops[0].in_ms, 1500);
    assert_eq!(decoded_markers2.loops[0].out_ms, 2500);

    let decoded_grid = refs::beatgrid(
        &refs::carrier_payload(&grid_value, "Serato BeatGrid").expect("BeatGrid envelope"),
    )
    .expect("BeatGrid payload");
    assert_eq!(decoded_grid.markers.len(), 2);
    assert_eq!(decoded_grid.markers[0].0, 0.5);
    assert_eq!(decoded_grid.markers[1].1, 129.0);

    let tags = crate::read_file_tags(&file.path).unwrap();
    assert_eq!(tags.title.as_deref(), Some("Night Drive"));
    assert_eq!(tags.bpm, Some(127.98));
    assert_eq!(tags.key.as_deref(), Some("F#m"));

    let payload = file.read_payload();
    assert!(payload.scan_complete);
    assert_eq!(payload.container, Some(SeratoContainer::Flac));

    // A second identical save is a semantic no-op.
    let before = fs::read(&file.path).unwrap();
    let report = write_snapshot(
        &file.path,
        &TrackTags {
            title: Some("Night Drive".into()),
            bpm: Some(127.98),
            key: Some("F#m".into()),
            ..TrackTags::default()
        },
        &snapshot,
    )
    .unwrap();
    assert!(!report.wrote(), "identical save rewrites nothing");
    assert_eq!(fs::read(&file.path).unwrap(), before);
}

#[test]
fn mp4_write_patches_both_marker_atoms_and_beatgrid() {
    let markers2 = mp4_markers2_writable();
    let legacy = mp4_legacy_writable();
    let grid = grid_payload(&[(0.0, 4), (1.5, 128.0f32.to_bits())]);
    let file = temp_file(
        "combined.m4a",
        &mp4_with_freeforms(&[
            (
                "com.serato.dj",
                "markersv2",
                &stored_carrier("Serato Markers2", &markers2, true),
                1,
            ),
            (
                "com.serato.dj",
                "markers",
                &stored_carrier("Serato Markers_", &legacy, true),
                1,
            ),
            (
                "com.serato.dj",
                "beatgrid",
                &stored_carrier("Serato BeatGrid", &grid, false),
                1,
            ),
            ("com.example", "note", b"keep-me", 1),
            ("com.serato.dj", "trackid", b"keep-me-serato", 1),
        ]),
    );

    let snapshot = SeratoWriteSnapshot {
        cues: Some(vec![
            SeratoCue {
                slot: 0,
                position_ms: 4321,
                label: Some("Drop".into()),
                color_rgb: Some(0x12_34_56),
            },
            SeratoCue {
                slot: 5,
                position_ms: 9000,
                label: Some("Late".into()),
                color_rgb: Some(0x00_FF_00),
            },
            SeratoCue {
                slot: 7,
                position_ms: 7000,
                label: Some("Seven".into()),
                color_rgb: Some(0x00_00_FF),
            },
        ]),
        loops: Some(vec![
            SeratoLoop {
                slot: 0,
                in_ms: 1500,
                out_ms: 2500,
                label: Some("Roll".into()),
                color_rgb: Some(0x00_11_22),
            },
            SeratoLoop {
                slot: 8,
                in_ms: 5500,
                out_ms: 6500,
                label: Some("LegacyOnly".into()),
                color_rgb: Some(0x00_33_44),
            },
        ]),
        grid: Some(SeratoWriteGrid::Native(SeratoBeatGrid {
            markers: vec![
                SeratoGridMarker::NonTerminal {
                    position_seconds: 0.5,
                    beats_to_next: 4,
                },
                SeratoGridMarker::Terminal {
                    position_seconds: 2.0,
                    bpm: 129.0,
                },
            ],
        })),
        colour: Some(Some(0x00_99_33)),
    };
    let report = write_snapshot(
        &file.path,
        &TrackTags {
            title: Some("Night Drive".into()),
            bpm: Some(127.98),
            key: Some("F#m".into()),
            ..TrackTags::default()
        },
        &snapshot,
    )
    .unwrap();
    assert!(report.wrote());
    for kind in SeratoWriteKind::ALL {
        assert_eq!(
            report.serato_outcome(kind),
            Some(FieldWrite::Written),
            "{kind:?}"
        );
    }

    let bytes = fs::read(&file.path).unwrap();
    let markers2_value = mp4_freeform_value(&bytes, "com.serato.dj", "markersv2");
    let legacy_value = mp4_freeform_value(&bytes, "com.serato.dj", "markers");
    let grid_value = mp4_freeform_value(&bytes, "com.serato.dj", "beatgrid");
    assert_stored_value(&markers2_value, true);
    assert_stored_value(&legacy_value, true);
    assert_stored_value(&grid_value, false);
    assert_eq!(
        mp4_freeform_value(&bytes, "com.example", "note"),
        b"keep-me",
        "an unrelated freeform atom survives"
    );
    assert_eq!(
        mp4_freeform_value(&bytes, "com.serato.dj", "trackid"),
        b"keep-me-serato",
        "an unknown com.serato.dj atom survives"
    );
    for name in ["markersv2", "markers", "beatgrid"] {
        assert_eq!(
            refs::mp4_freeform_data_type(&bytes, "com.serato.dj", name),
            Some(1),
            "{name} must be stored as UTF-8"
        );
    }

    let decoded_markers2 = refs::markers2(
        &refs::carrier_payload(&markers2_value, "Serato Markers2").expect("Markers2 envelope"),
    );
    assert_eq!(
        decoded_markers2
            .cues
            .iter()
            .map(|cue| (cue.slot, cue.position_ms))
            .collect::<Vec<_>>(),
        vec![(0, 4321), (5, 9000), (7, 7000)],
        "cues above slot 4 exist only in markersv2"
    );
    assert_eq!(
        decoded_markers2
            .loops
            .iter()
            .map(|saved| (saved.slot, saved.in_ms, saved.out_ms))
            .collect::<Vec<_>>(),
        vec![(0, 1500, 2500)]
    );
    assert_eq!(decoded_markers2.color, Some(0x00_99_33));
    assert_eq!(decoded_markers2.bpm_lock, Some(true));
    assert_eq!(decoded_markers2.opaque.len(), 1, "FLIP survives");

    let decoded_legacy = refs::legacy_mp4(
        &refs::carrier_payload(&legacy_value, "Serato Markers_").expect("Markers_ envelope"),
    );
    assert_eq!(decoded_legacy.cues[0], Some(4321));
    assert_eq!(decoded_legacy.cues[1], None);
    assert_eq!(decoded_legacy.cues[2], None);
    assert_eq!(decoded_legacy.cues[3], None);
    assert_eq!(decoded_legacy.cues[4], None);
    assert_eq!(decoded_legacy.loops[0], Some((1500, 2500)));
    assert_eq!(decoded_legacy.loops[7], None);
    assert_eq!(decoded_legacy.loops[8], Some((5500, 6500)));
    for (index, entry) in decoded_legacy.shadows.iter().enumerate() {
        assert_eq!(
            &entry[8..14],
            &[0x00, 0xFF, 0xFF, 0xFF, 0xFF, 0x00],
            "entry {index} reserved bytes"
        );
        let expected_type = if index < 5 {
            if decoded_legacy.cues[index].is_some() {
                1
            } else {
                0
            }
        } else {
            3
        };
        assert_eq!(entry[17], expected_type, "entry {index} type");
    }
    assert_eq!(
        decoded_legacy.footer_color & 0x00FF_FFFF,
        0x00FF_FFFF,
        "the legacy footer is not ours to rewrite"
    );

    let decoded_grid = refs::beatgrid(
        &refs::carrier_payload(&grid_value, "Serato BeatGrid").expect("BeatGrid envelope"),
    )
    .expect("BeatGrid payload");
    assert_eq!(decoded_grid.markers[0].0, 0.5);
    assert_eq!(decoded_grid.markers[1].1, 129.0);

    let payload = file.read_payload();
    assert!(payload.scan_complete);
    assert_eq!(payload.container, Some(SeratoContainer::Mp4));
    assert_eq!(
        payload
            .cues
            .iter()
            .map(|cue| (cue.slot, cue.position_ms))
            .collect::<Vec<_>>(),
        vec![(0, 4321), (5, 9000), (7, 7000)]
    );
    assert_eq!(
        payload
            .loops
            .iter()
            .map(|saved| (saved.slot, saved.in_ms, saved.out_ms))
            .collect::<Vec<_>>(),
        vec![(0, 1500, 2500), (8, 5500, 6500)]
    );

    use lofty::config::ParseOptions;
    use lofty::file::AudioFile;
    use lofty::mp4::Mp4File;
    use lofty::tag::Accessor as _;
    let mut source = fs::File::open(&file.path).unwrap();
    let mp4 = Mp4File::read_from(&mut source, ParseOptions::new().read_properties(false)).unwrap();
    assert_eq!(
        mp4.ilst().and_then(|ilst| ilst.title()).as_deref(),
        Some("Night Drive")
    );
    assert_eq!(
        refs::mp4_freeforms(&bytes)
            .into_iter()
            .find(|(mean, name, _)| mean == "com.apple.iTunes" && name == "BPM")
            .map(|(_, _, value)| value),
        Some(b"127.98".to_vec())
    );
    assert_eq!(
        refs::mp4_freeforms(&bytes)
            .into_iter()
            .find(|(mean, name, _)| mean == "com.apple.iTunes" && name == "initialkey")
            .map(|(_, _, value)| value),
        Some(b"F#m".to_vec())
    );

    // A second identical save is a semantic no-op.
    let before = fs::read(&file.path).unwrap();
    let report = write_snapshot(
        &file.path,
        &TrackTags {
            title: Some("Night Drive".into()),
            bpm: Some(127.98),
            key: Some("F#m".into()),
            ..TrackTags::default()
        },
        &snapshot,
    )
    .unwrap();
    assert!(!report.wrote(), "identical save rewrites nothing");
    assert_eq!(fs::read(&file.path).unwrap(), before);
}

#[test]
fn mp4_clear_synchronises_both_marker_atoms() {
    let file = temp_file(
        "clear.m4a",
        &mp4_with_freeforms(&[
            (
                "com.serato.dj",
                "markersv2",
                &stored_carrier("Serato Markers2", &mp4_markers2_writable(), true),
                1,
            ),
            (
                "com.serato.dj",
                "markers",
                &stored_carrier("Serato Markers_", &mp4_legacy_writable(), true),
                1,
            ),
        ]),
    );
    let snapshot = SeratoWriteSnapshot {
        cues: Some(Vec::new()),
        loops: Some(Vec::new()),
        ..Default::default()
    };
    let report = write_snapshot(&file.path, &TrackTags::default(), &snapshot).unwrap();
    assert_eq!(
        report.serato_outcome(SeratoWriteKind::Cues),
        Some(FieldWrite::Written)
    );
    assert_eq!(
        report.serato_outcome(SeratoWriteKind::Loops),
        Some(FieldWrite::Written)
    );

    let bytes = fs::read(&file.path).unwrap();
    let markers2 = refs::markers2(
        &refs::carrier_payload(
            &mp4_freeform_value(&bytes, "com.serato.dj", "markersv2"),
            "Serato Markers2",
        )
        .unwrap(),
    );
    assert!(markers2.cues.is_empty());
    assert!(markers2.loops.is_empty());
    assert_eq!(markers2.color, Some(0x0011_2233));
    assert_eq!(markers2.bpm_lock, Some(true));
    assert_eq!(markers2.opaque.len(), 1);

    let legacy = refs::legacy_mp4(
        &refs::carrier_payload(
            &mp4_freeform_value(&bytes, "com.serato.dj", "markers"),
            "Serato Markers_",
        )
        .unwrap(),
    );
    assert!(legacy.cues.iter().all(Option::is_none));
    assert!(legacy.loops.iter().all(Option::is_none));
}

#[test]
fn mp4_write_promotes_unset_legacy_cue_and_preserves_locks() {
    let mut entries = empty_legacy();
    entries[1] = LegacyEntry {
        start: Some(1234),
        end: None,
        color: 0x00_11_22,
    };
    let mut legacy = legacy_payload_mp4(&entries);
    // Loop slot 8 starts locked, like the upstream fixture's "Locked ILoop";
    // cue slot 1 is a locked entry whose position this write does not change.
    legacy[6 + 13 * 19 + 18] = 1;
    legacy[6 + 19 + 18] = 1;
    let file = temp_file(
        "promote.m4a",
        &mp4_with_freeforms(&[
            (
                "com.serato.dj",
                "markersv2",
                &stored_carrier("Serato Markers2", &mp4_markers2_writable(), true),
                1,
            ),
            (
                "com.serato.dj",
                "markers",
                &stored_carrier("Serato Markers_", &legacy, true),
                1,
            ),
        ]),
    );
    let snapshot = SeratoWriteSnapshot {
        cues: Some(vec![
            SeratoCue {
                slot: 1,
                position_ms: 1234,
                label: Some("Unchanged".into()),
                color_rgb: Some(0x00_11_22),
            },
            SeratoCue {
                slot: 2,
                position_ms: 7777,
                label: Some("Promoted".into()),
                color_rgb: Some(0x00_11_22),
            },
        ]),
        loops: Some(vec![SeratoLoop {
            slot: 8,
            in_ms: 4000,
            out_ms: 5000,
            label: Some("LegacyOnly".into()),
            color_rgb: Some(0x00_33_44),
        }]),
        ..Default::default()
    };
    let report = write_snapshot(&file.path, &TrackTags::default(), &snapshot).unwrap();
    assert_eq!(
        report.serato_outcome(SeratoWriteKind::Cues),
        Some(FieldWrite::Written)
    );
    assert_eq!(
        report.serato_outcome(SeratoWriteKind::Loops),
        Some(FieldWrite::Written)
    );

    let bytes = fs::read(&file.path).unwrap();
    let legacy = refs::legacy_mp4(
        &refs::carrier_payload(
            &mp4_freeform_value(&bytes, "com.serato.dj", "markers"),
            "Serato Markers_",
        )
        .unwrap(),
    );
    // Slot 2 was an empty placeholder; promoting it must set the position and
    // Serato's canonical "set cue" type, with its untouched lock byte still 0.
    assert_eq!(legacy.cues[2], Some(7777));
    assert_eq!(legacy.shadows[2][17], 1, "promoted cue type");
    assert_eq!(legacy.shadows[2][18], 0, "promoted cue lock");
    // Slot 1 is touched by the full-slot rewrite but keeps its position, so its
    // existing lock must survive and its canonical type is restored.
    assert_eq!(legacy.cues[1], Some(1234));
    assert_eq!(legacy.shadows[1][17], 1, "unchanged cue type");
    assert_eq!(legacy.shadows[1][18], 1, "unchanged cue lock is preserved");
    // A slot the request leaves unset keeps the canonical unset cue type and
    // gets its lock cleared because the position sentinel is written.
    assert_eq!(legacy.shadows[0][17], 0, "unset cue type");
    assert_eq!(legacy.shadows[0][18], 0, "unset cue lock");
    // The edited loop keeps the loop type; its lock is preserved. Cleared loop
    // slots stay loop-typed with their lock cleared, like Serato's own export.
    assert_eq!(legacy.loops[8], Some((4000, 5000)));
    assert_eq!(legacy.shadows[13][17], 3, "set loop type");
    assert_eq!(legacy.shadows[13][18], 1, "set loop lock is preserved");
    assert_eq!(legacy.shadows[12][17], 3, "unset loop type");
    assert_eq!(legacy.shadows[12][18], 0, "unset loop lock");
}

#[test]
fn mp4_legacy_only_refuses_unrepresentable_cue_slots() {
    let mut entries = empty_legacy();
    entries[0] = LegacyEntry {
        start: Some(1000),
        end: None,
        color: 0x11_22_33,
    };
    let legacy = legacy_payload_mp4(&entries);
    let file = temp_file(
        "legacy-only.m4a",
        &mp4_with_freeforms(&[(
            "com.serato.dj",
            "markers",
            &stored_carrier("Serato Markers_", &legacy, true),
            1,
        )]),
    );
    let before = fs::read(&file.path).unwrap();

    let refused = SeratoWriteSnapshot {
        cues: Some(vec![
            SeratoCue {
                slot: 0,
                position_ms: 1000,
                label: None,
                color_rgb: None,
            },
            SeratoCue {
                slot: 5,
                position_ms: 5000,
                label: None,
                color_rgb: None,
            },
        ]),
        ..Default::default()
    };
    let report = write_snapshot(&file.path, &TrackTags::default(), &refused).unwrap();
    assert_eq!(
        report.serato_outcome(SeratoWriteKind::Cues),
        Some(FieldWrite::Refused),
        "slots 5+ have no Markers2 frame to carry them"
    );
    assert!(!report.wrote(), "a refused cue request changes nothing");
    assert_eq!(fs::read(&file.path).unwrap(), before);

    // Without the unrepresentable slot, the same legacy-only file is writable.
    let representable = SeratoWriteSnapshot {
        cues: Some(vec![SeratoCue {
            slot: 0,
            position_ms: 2000,
            label: None,
            color_rgb: None,
        }]),
        ..Default::default()
    };
    let report = write_snapshot(&file.path, &TrackTags::default(), &representable).unwrap();
    assert_eq!(
        report.serato_outcome(SeratoWriteKind::Cues),
        Some(FieldWrite::Written)
    );
    let bytes = fs::read(&file.path).unwrap();
    let after = refs::legacy_mp4(
        &refs::carrier_payload(
            &mp4_freeform_value(&bytes, "com.serato.dj", "markers"),
            "Serato Markers_",
        )
        .unwrap(),
    );
    assert_eq!(after.cues[0], Some(2000));
}

#[test]
fn mp4_legacy_loop_with_unset_end_keeps_markers2_end() {
    let markers2 = markers2_payload(&[("LOOP", loop_record(0, 1000, 5000, [1, 2, 3], 1, "Roll"))]);
    let mut entries = empty_legacy();
    entries[5] = LegacyEntry {
        start: Some(3000),
        end: None,
        color: 0,
    };
    let legacy = legacy_payload_mp4(&entries);
    let file = mp4_with(&[
        (
            "markersv2",
            &stored_carrier("Serato Markers2", &markers2, true),
        ),
        ("markers", &stored_carrier("Serato Markers_", &legacy, true)),
    ]);
    let payload = payload_of("legacy-loop-start.m4a", &file);
    assert_eq!(
        payload
            .loops
            .iter()
            .map(|saved| (saved.slot, saved.in_ms, saved.out_ms))
            .collect::<Vec<_>>(),
        vec![(0, 3000, 5000)],
        "a set legacy start with an unset end overrides only the start"
    );
}

#[test]
fn trailing_vorbis_comment_bytes_mark_the_scan_incomplete() {
    let stored = fixture("flac/beatgrid/analyzed.octet-stream");
    let file = flac_with_comment_tail(&[("SERATO_BEATGRID", &stored)], b"\xAA");
    let payload = payload_of("trailing.flac", &file);
    assert_eq!(payload.container, Some(SeratoContainer::Flac));
    assert!(
        !payload.scan_complete,
        "bytes after the declared Vorbis items make the scan untrustworthy"
    );
}

#[test]
fn text_only_saves_restore_duplicate_malformed_values() {
    let malformed = b"\xFF\x80".to_vec();
    let file = temp_file(
        "duplicate-malformed.flac",
        &flac_with(&[
            ("TITLE", b"Old".as_slice()),
            ("SERATO_BEATGRID", malformed.as_slice()),
            ("SERATO_BEATGRID", malformed.as_slice()),
        ]),
    );
    let report = write_track_payload(
        &file.path,
        &TrackTags {
            title: Some("New".into()),
            ..TrackTags::default()
        },
        None,
    )
    .unwrap();
    assert!(report.wrote());

    let bytes = fs::read(&file.path).unwrap();
    let restored: Vec<Vec<u8>> = refs::flac_comments(&bytes)
        .into_iter()
        .filter(|(key, _)| key == "SERATO_BEATGRID")
        .map(|(_, value)| value)
        .collect();
    assert_eq!(
        restored,
        vec![malformed.clone(), malformed],
        "both identical malformed values survive, by occurrence count"
    );
}

#[test]
fn text_only_saves_keep_flac_serato_values_including_malformed() {
    let markers2_value = stored_carrier("Serato Markers2", &flac_markers2_writable(), true);
    let malformed_grid = b"\xFF\xFE\x00\x80".to_vec();
    let file = temp_file(
        "preserve.flac",
        &flac_carrier(&[
            ("SERATO_MARKERS_V2", markers2_value.clone()),
            ("SERATO_BEATGRID", malformed_grid.clone()),
            ("UNRELATED", b"keep-me".to_vec()),
            ("SERATO_TRACK_ID", b"keep-me-serato".to_vec()),
        ]),
    );
    assert!(!file.read_payload().scan_complete);

    let report = write_track_payload(
        &file.path,
        &TrackTags {
            title: Some("Night Drive".into()),
            bpm: Some(127.98),
            key: Some("F#m".into()),
            ..TrackTags::default()
        },
        None,
    )
    .unwrap();
    assert!(report.wrote());

    let bytes = fs::read(&file.path).unwrap();
    assert_eq!(flac_value(&bytes, "SERATO_MARKERS_V2"), markers2_value);
    assert_eq!(flac_value(&bytes, "SERATO_BEATGRID"), malformed_grid);
    assert_eq!(flac_value(&bytes, "UNRELATED"), b"keep-me");
    assert_eq!(flac_value(&bytes, "SERATO_TRACK_ID"), b"keep-me-serato");
    let payload = file.read_payload();
    assert_eq!(payload.container, Some(SeratoContainer::Flac));

    // A combined text + grid write on a fresh incomplete scan still writes the
    // ordinary fields; the vendor frames are left byte-identical. (A fresh
    // carrier avoids re-saving an audio-less synthetic FLAC, which exercises a
    // separate Lofty resize bug.)
    let combined = temp_file(
        "combined.flac",
        &flac_carrier(&[
            ("SERATO_MARKERS_V2", markers2_value.clone()),
            ("SERATO_BEATGRID", malformed_grid.clone()),
            ("UNRELATED", b"keep-me".to_vec()),
            ("SERATO_TRACK_ID", b"keep-me-serato".to_vec()),
        ]),
    );
    let snapshot = SeratoWriteSnapshot {
        grid: Some(SeratoWriteGrid::Native(SeratoBeatGrid {
            markers: vec![SeratoGridMarker::Terminal {
                position_seconds: 0.5,
                bpm: 128.0,
            }],
        })),
        ..Default::default()
    };
    let report = write_snapshot(
        &combined.path,
        &TrackTags {
            title: Some("Grid Edit".into()),
            ..TrackTags::default()
        },
        &snapshot,
    )
    .unwrap();
    assert!(report.wrote(), "ordinary fields are still written");
    assert_eq!(
        report.serato_outcome(SeratoWriteKind::Grid),
        Some(FieldWrite::Refused)
    );
    let bytes = fs::read(&combined.path).unwrap();
    assert_eq!(flac_value(&bytes, "SERATO_MARKERS_V2"), markers2_value);
    assert_eq!(flac_value(&bytes, "SERATO_BEATGRID"), malformed_grid);
    assert_eq!(flac_value(&bytes, "SERATO_TRACK_ID"), b"keep-me-serato");
    assert_eq!(
        crate::read_file_tags(&combined.path)
            .unwrap()
            .title
            .as_deref(),
        Some("Grid Edit")
    );
}

#[test]
fn text_only_saves_keep_mp4_serato_values_including_malformed() {
    let markers2_value = stored_carrier("Serato Markers2", &mp4_markers2_writable(), true);
    let malformed_grid = b"\xFF\x80".to_vec();
    let file = temp_file(
        "preserve.m4a",
        &mp4_with_freeforms(&[
            ("com.serato.dj", "markersv2", &markers2_value, 1),
            ("com.serato.dj", "beatgrid", &malformed_grid, 99),
            ("com.example", "note", b"keep-me", 1),
            ("com.serato.dj", "trackid", b"keep-me-serato", 1),
        ]),
    );
    assert!(!file.read_payload().scan_complete);

    let report = write_track_payload(
        &file.path,
        &TrackTags {
            title: Some("Night Drive".into()),
            bpm: Some(127.98),
            key: Some("F#m".into()),
            ..TrackTags::default()
        },
        None,
    )
    .unwrap();
    assert!(report.wrote());

    let bytes = fs::read(&file.path).unwrap();
    assert_eq!(
        mp4_freeform_value(&bytes, "com.serato.dj", "markersv2"),
        markers2_value
    );
    assert_eq!(
        mp4_freeform_value(&bytes, "com.serato.dj", "beatgrid"),
        malformed_grid
    );
    assert_eq!(
        mp4_freeform_value(&bytes, "com.example", "note"),
        b"keep-me"
    );
    assert_eq!(
        mp4_freeform_value(&bytes, "com.serato.dj", "trackid"),
        b"keep-me-serato"
    );
    let payload = file.read_payload();
    assert_eq!(payload.container, Some(SeratoContainer::Mp4));
    let beatgrid = frames_by_kind(&payload, SeratoFrameKind::BeatGrid)
        .into_iter()
        .next()
        .expect("bad beatgrid atom is retained");
    assert_eq!(beatgrid.status, FrameStatus::Invalid);
    assert_eq!(beatgrid.stored.as_deref(), Some(malformed_grid.as_slice()));

    // A combined text + grid write on a fresh incomplete scan still writes the
    // ordinary fields; the vendor frames are left byte-identical. (A fresh
    // carrier keeps the synthetic MP4's missing audio track out of the second
    // generation.)
    let combined = temp_file(
        "combined.m4a",
        &mp4_with_freeforms(&[
            ("com.serato.dj", "markersv2", &markers2_value, 1),
            ("com.serato.dj", "beatgrid", &malformed_grid, 99),
            ("com.example", "note", b"keep-me", 1),
            ("com.serato.dj", "trackid", b"keep-me-serato", 1),
        ]),
    );
    let snapshot = SeratoWriteSnapshot {
        grid: Some(SeratoWriteGrid::Native(SeratoBeatGrid {
            markers: vec![SeratoGridMarker::Terminal {
                position_seconds: 0.5,
                bpm: 128.0,
            }],
        })),
        ..Default::default()
    };
    let report = write_snapshot(
        &combined.path,
        &TrackTags {
            title: Some("Grid Edit".into()),
            ..TrackTags::default()
        },
        &snapshot,
    )
    .unwrap();
    assert!(report.wrote(), "ordinary fields are still written");
    assert_eq!(
        report.serato_outcome(SeratoWriteKind::Grid),
        Some(FieldWrite::Refused)
    );
    let bytes = fs::read(&combined.path).unwrap();
    assert_eq!(
        mp4_freeform_value(&bytes, "com.serato.dj", "markersv2"),
        markers2_value
    );
    assert_eq!(
        mp4_freeform_value(&bytes, "com.serato.dj", "beatgrid"),
        malformed_grid
    );
    assert_eq!(
        mp4_freeform_value(&bytes, "com.serato.dj", "trackid"),
        b"keep-me-serato"
    );

    use lofty::config::ParseOptions;
    use lofty::file::AudioFile;
    use lofty::mp4::Mp4File;
    use lofty::tag::Accessor as _;
    let mut source = fs::File::open(&combined.path).unwrap();
    let mp4 = Mp4File::read_from(&mut source, ParseOptions::new().read_properties(false)).unwrap();
    assert_eq!(
        mp4.ilst().and_then(|ilst| ilst.title()).as_deref(),
        Some("Grid Edit")
    );
}

#[test]
fn injected_stage_failure_leaves_flac_and_mp4_carriers_untouched() {
    let markers2 = flac_markers2_writable();
    let grid = grid_payload(&[(0.0, 4), (1.5, 128.0f32.to_bits())]);
    let flac = temp_file(
        "fault.flac",
        &flac_carrier(&[
            (
                "SERATO_MARKERS_V2",
                stored_carrier("Serato Markers2", &markers2, true),
            ),
            (
                "SERATO_BEATGRID",
                stored_carrier("Serato BeatGrid", &grid, true),
            ),
        ]),
    );
    let legacy = mp4_legacy_writable();
    let mp4 = temp_file(
        "fault.m4a",
        &mp4_with_freeforms(&[
            (
                "com.serato.dj",
                "markersv2",
                &stored_carrier("Serato Markers2", &mp4_markers2_writable(), true),
                1,
            ),
            (
                "com.serato.dj",
                "markers",
                &stored_carrier("Serato Markers_", &legacy, true),
                1,
            ),
        ]),
    );
    let snapshot = SeratoWriteSnapshot {
        cues: Some(vec![SeratoCue {
            slot: 0,
            position_ms: 2000,
            label: None,
            color_rgb: Some(0x00_00_FF),
        }]),
        ..Default::default()
    };
    for file in [&flac, &mp4] {
        let before = fs::read(&file.path).unwrap();
        inject_fault(Some(FaultPoint::AfterSave));
        let result = write_snapshot(&file.path, &TrackTags::default(), &snapshot);
        inject_fault(None);
        assert!(result.is_err(), "{} must fail", file.path.display());
        assert_eq!(fs::read(&file.path).unwrap(), before);
    }
}

#[test]
fn ordinary_write_survives_untouched_carrier_reenvelope() {
    // A valid Markers2 carrier with a trailing NUL is accepted by the reader;
    // Lofty drops that NUL when it re-encodes the carrier. The ordinary fields
    // must still be written, and the untouched vendor frame must stay
    // semantically identical.
    let grid = grid_payload(&[(0.0, 4u32), (2.0, 120.0f32.to_bits())]);
    let mut flac_markers2 = stored_carrier("Serato Markers2", &flac_markers2_writable(), true);
    flac_markers2.push(0);
    let flac = temp_file(
        "reenvelope.flac",
        &flac_with_comment_tail(
            &[
                ("SERATO_MARKERS_V2", &flac_markers2),
                (
                    "SERATO_BEATGRID",
                    &stored_carrier("Serato BeatGrid", &grid, true),
                ),
            ],
            b"trailing bytes make the scan incomplete",
        ),
    );
    let flac_before = flac.read_payload();
    assert!(!flac_before.scan_complete);
    assert_eq!(
        status_of(&flac_before, SeratoFrameKind::Markers2),
        FrameStatus::Valid
    );
    let flac_markers2_before = frames_by_kind(&flac_before, SeratoFrameKind::Markers2)[0]
        .payload
        .clone();

    let mut mp4_markers2 = stored_carrier("Serato Markers2", &mp4_markers2_writable(), true);
    mp4_markers2.push(0);
    let mp4 = temp_file(
        "reenvelope.m4a",
        &mp4_with_freeforms(&[
            ("com.serato.dj", "markersv2", &mp4_markers2, 1),
            // A non-UTF-8 data atom marks the scan incomplete; Markers2 itself
            // is still valid.
            ("com.serato.dj", "beatgrid", b"\xFF", 99),
        ]),
    );
    let mp4_before = mp4.read_payload();
    assert!(!mp4_before.scan_complete);
    assert_eq!(
        status_of(&mp4_before, SeratoFrameKind::Markers2),
        FrameStatus::Valid
    );
    let mp4_markers2_before = frames_by_kind(&mp4_before, SeratoFrameKind::Markers2)[0]
        .payload
        .clone();

    let snapshot = SeratoWriteSnapshot {
        grid: Some(SeratoWriteGrid::Native(SeratoBeatGrid {
            markers: vec![SeratoGridMarker::Terminal {
                position_seconds: 0.5,
                bpm: 128.0,
            }],
        })),
        ..Default::default()
    };
    let tags = TrackTags {
        title: Some("Re-enveloped".into()),
        bpm: Some(128.0),
        ..TrackTags::default()
    };
    for (file, markers2_before) in [(&flac, flac_markers2_before), (&mp4, mp4_markers2_before)] {
        let report = write_snapshot(&file.path, &tags, &snapshot).unwrap();
        assert!(report.wrote());
        assert_eq!(
            report.track.outcome(TagField::Title),
            Some(FieldWrite::Written)
        );
        assert_eq!(
            report.serato_outcome(SeratoWriteKind::Grid),
            Some(FieldWrite::Refused)
        );
        assert_eq!(
            frames_by_kind(&file.read_payload(), SeratoFrameKind::Markers2)[0].payload,
            markers2_before
        );
    }
    assert_eq!(
        crate::read_file_tags(&flac.path).unwrap().title.as_deref(),
        Some("Re-enveloped")
    );

    use lofty::config::ParseOptions;
    use lofty::file::AudioFile;
    use lofty::mp4::Mp4File;
    use lofty::tag::Accessor as _;
    let mut source = fs::File::open(&mp4.path).unwrap();
    let tagged =
        Mp4File::read_from(&mut source, ParseOptions::new().read_properties(false)).unwrap();
    assert_eq!(
        tagged.ilst().and_then(|ilst| ilst.title()).as_deref(),
        Some("Re-enveloped")
    );
}
