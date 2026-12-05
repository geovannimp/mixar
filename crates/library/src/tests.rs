use super::*;
#[cfg(feature = "analysis")]
use crate::analysis::{
    compute_file_analysis, persist_analysis_result, preferred_loudness_lufs, ComputedFileAnalysis,
};
use bus_api::Command;
use std::io::Write;

/// Run one raw statement on the library's connection.
fn exec_raw(db: &crate::db::Db, sql: impl Into<String>) {
    use sea_orm::{ConnectionTrait, DatabaseBackend, Statement};

    db.conn()
        .unwrap()
        .as_connection()
        .execute_raw(Statement::from_string(DatabaseBackend::Sqlite, sql.into()))
        .unwrap();
}

/// Drop `drops` columns and forget only the baseline ledger row, so reopening
/// runs the baseline again while later migrations stay recorded.
pub(crate) fn emulate_prebaseline(db_path: &Path, drops: &[(String, String)]) {
    let ledger = crate::db::SEAQL_MIGRATIONS_TABLE;
    let version = crate::migrations::VERSION_COLUMN;
    let conn = rusqlite::Connection::open(db_path).unwrap();
    let mut sql = String::new();
    for (table, column) in drops {
        sql.push_str(&format!("ALTER TABLE {table} DROP COLUMN {column};\n"));
    }
    sql.push_str(&format!(
        "DELETE FROM {ledger} WHERE {version} = '{}';",
        crate::migrations::BASELINE_VERSION
    ));
    conn.execute_batch(&sql).unwrap();
}

/// Trigger the rollback test installs on `track_hot_cue`.
const REJECT_HOT_CUE_TRIGGER: &str = "reject_hot_cue_insert";

pub(crate) fn write_minimal_wav(path: &Path) {
    let mut file = std::fs::File::create(path).unwrap();
    let data_size: u32 = 16;
    let file_size: u32 = 36 + data_size;
    file.write_all(b"RIFF").unwrap();
    file.write_all(&file_size.to_le_bytes()).unwrap();
    file.write_all(b"WAVEfmt ").unwrap();
    file.write_all(&16u32.to_le_bytes()).unwrap();
    file.write_all(&1u16.to_le_bytes()).unwrap();
    file.write_all(&1u16.to_le_bytes()).unwrap();
    file.write_all(&8000u32.to_le_bytes()).unwrap();
    file.write_all(&8000u32.to_le_bytes()).unwrap();
    file.write_all(&1u16.to_le_bytes()).unwrap();
    file.write_all(&8u16.to_le_bytes()).unwrap();
    file.write_all(b"data").unwrap();
    file.write_all(&data_size.to_le_bytes()).unwrap();
    file.write_all(&[0u8; 16]).unwrap();
}

/// Mono 16-bit PCM WAV from integer frames: one writer for every test signal.
fn write_mono_wav(path: &Path, sample_rate: u32, samples: &[i16]) {
    let mut pcm = Vec::with_capacity(samples.len() * 2);
    for sample in samples {
        pcm.extend_from_slice(&sample.to_le_bytes());
    }
    let data_size = pcm.len() as u32;
    let file_size = 36 + data_size;
    let byte_rate = sample_rate * 2;
    let mut file = std::fs::File::create(path).unwrap();
    file.write_all(b"RIFF").unwrap();
    file.write_all(&file_size.to_le_bytes()).unwrap();
    file.write_all(b"WAVEfmt ").unwrap();
    file.write_all(&16u32.to_le_bytes()).unwrap();
    file.write_all(&1u16.to_le_bytes()).unwrap(); // PCM
    file.write_all(&1u16.to_le_bytes()).unwrap(); // mono
    file.write_all(&sample_rate.to_le_bytes()).unwrap();
    file.write_all(&byte_rate.to_le_bytes()).unwrap();
    file.write_all(&2u16.to_le_bytes()).unwrap(); // block align
    file.write_all(&16u16.to_le_bytes()).unwrap(); // bits
    file.write_all(b"data").unwrap();
    file.write_all(&data_size.to_le_bytes()).unwrap();
    file.write_all(&pcm).unwrap();
}

/// 16-bit sine frames at `freq_hz`.
///
/// `amplitude` is asked for the sample's time in seconds, so a stepped signal
/// varies its level without a second copy of the generator.
fn sine_samples(
    frames: usize,
    sample_rate: u32,
    freq_hz: f32,
    amplitude: impl Fn(f32) -> f32,
) -> Vec<i16> {
    (0..frames)
        .map(|index| {
            let time = index as f32 / sample_rate as f32;
            (amplitude(time)
                * (2.0 * std::f32::consts::PI * freq_hz * time).sin()
                * i16::MAX as f32) as i16
        })
        .collect()
}

/// Mono 16-bit PCM sine (~3s @ 48 kHz) so EBU R128 loudness stays finite.
pub(crate) fn write_analysis_wav(path: &Path) {
    let sample_rate = 48_000u32;
    let samples = sine_samples((sample_rate * 3) as usize, sample_rate, 440.0, |_| 0.25);
    write_mono_wav(path, sample_rate, &samples);
}

/// Mono 16-bit PCM: `silence_ms` of digital silence, then a 0.5-amplitude
/// 440 Hz tone for `tone_ms`, so the cue is always at `silence_ms`.
#[cfg(feature = "analysis")]
fn write_silence_then_tone_wav(path: &Path, silence_ms: u32, tone_ms: u32, sample_rate: u32) {
    let frames = |ms: u32| (u64::from(sample_rate) * u64::from(ms) / 1000) as usize;
    let mut samples = vec![0i16; frames(silence_ms)];
    samples.extend(sine_samples(frames(tone_ms), sample_rate, 440.0, |_| 0.5));
    write_mono_wav(path, sample_rate, &samples);
}

/// Mono 16-bit PCM 1 kHz tone: amplitude 0.9 for the first second, 0.1 after
/// (plus a little tail so window ends never clamp against the duration).
///
/// Keep in sync with `stepped_tone` in `crates/audio-core/src/waveform/mod.rs`
/// (test module): same carrier, same 0.9 → 0.1 step at one second. This path
/// decodes a real file, so the signal is written as PCM rather than reusing that
/// `Vec<f32>` builder.
fn write_stepped_wav(path: &Path, sample_rate: u32, frames: usize) {
    let samples = sine_samples(frames, sample_rate, 1_000.0, |time| {
        if time < 1.0 {
            0.9
        } else {
            0.1
        }
    });
    write_mono_wav(path, sample_rate, &samples);
}

#[test]
fn import_and_get_track_round_trip() {
    let dir = tempfile::tempdir().unwrap();
    let wav = dir.path().join("track.wav");
    write_minimal_wav(&wav);
    let lib = LibraryManager::open_in_memory(LibraryConfig::default()).unwrap();
    let track = lib.import_file_path(&wav).unwrap();

    assert_eq!(track.metadata().title.as_deref(), Some("track"));
    let fetched = lib.get_track(track.id()).unwrap().unwrap();
    assert_eq!(fetched.file().unwrap().path(), track.file().unwrap().path());
}

#[test]
fn import_track_inserts_missing_file_track() {
    let dir = tempfile::tempdir().unwrap();
    // Deliberately absent: import_track must not require the file on disk.
    let missing = dir.path().join("gone.flac");
    let metadata = TrackMetadata {
        title: Some("Gone".into()),
        bpm: Some(128.0),
        ..TrackMetadata::default()
    };

    let mut lib = LibraryManager::open_in_memory(LibraryConfig::default()).unwrap();
    let imported = lib.import_track(&missing, &metadata).unwrap();
    assert!(imported.created, "first import inserts the track");
    assert_eq!(imported.source.metadata().title.as_deref(), Some("Gone"));

    let fetched = lib.get_track(imported.source.id()).unwrap().unwrap();
    assert_eq!(fetched.file().unwrap().path(), missing.as_path());

    // Second import of the same path is an update, not a new row.
    let again = lib.import_track(&missing, &metadata).unwrap();
    assert!(!again.created, "re-import updates the existing row");
}

fn serato_play_count_baseline(lib: &LibraryManager, id: &TrackId) -> i64 {
    use sea_orm::EntityTrait;
    crate::entity::TrackEntity::find_by_id(id.as_str())
        .one(lib.db.conn().unwrap().as_connection())
        .unwrap()
        .expect("track row")
        .serato_play_count_baseline
}
pub(crate) fn serato_play_count_tag(value: &str) -> Vec<u8> {
    let mut data = vec![0u8];
    data.extend_from_slice(b"SERATO_PLAYCOUNT");
    data.push(0);
    data.extend_from_slice(value.as_bytes());
    id3_tag(&[id3_frame(b"TXXX", &data)])
}
#[test]
fn serato_play_count_baseline_is_stored_once_on_import() {
    let dir = tempfile::tempdir().unwrap();
    let path = dir.path().join("baseline.wav");
    write_tagged_wav(&path, &serato_play_count_tag("12"));
    let lib = LibraryManager::open_in_memory(LibraryConfig::default()).unwrap();
    let id = lib.import_file_path(&path).unwrap().id().clone();
    assert_eq!(serato_play_count_baseline(&lib, &id), 12);
    // A later tag value must never move the stored baseline.
    write_tagged_wav(&path, &serato_play_count_tag("99"));
    lib.refresh_file_source(&path).unwrap();
    assert_eq!(serato_play_count_baseline(&lib, &id), 12, "refresh");
    lib.import_file_path(&path).unwrap();
    assert_eq!(serato_play_count_baseline(&lib, &id), 12, "re-import");
    // An untagged file has a real zero baseline, not an absent one.
    let bare = dir.path().join("bare.wav");
    write_minimal_wav(&bare);
    let bare_id = lib.import_file_path(&bare).unwrap().id().clone();
    assert_eq!(serato_play_count_baseline(&lib, &bare_id), 0);
}
#[test]
fn import_track_seeds_play_count_baseline_from_the_file() {
    let dir = tempfile::tempdir().unwrap();
    let path = dir.path().join("adapter.wav");
    write_tagged_wav(&path, &serato_play_count_tag("12"));
    let mut lib = LibraryManager::open_in_memory(LibraryConfig::default()).unwrap();

    let imported = lib.import_track(&path, &TrackMetadata::default()).unwrap();
    assert!(imported.created, "first adapter import inserts the track");
    assert_eq!(serato_play_count_baseline(&lib, imported.source.id()), 12);

    // The baseline is insert-only: a later adapter import keeps the first value
    // even when the file tag has moved on.
    write_tagged_wav(&path, &serato_play_count_tag("99"));
    let again = lib.import_track(&path, &TrackMetadata::default()).unwrap();
    assert!(!again.created, "re-import updates the existing row");
    assert_eq!(
        serato_play_count_baseline(&lib, imported.source.id()),
        12,
        "existing row keeps its baseline"
    );
}

#[test]
fn update_track_metadata_normalizes_key_and_blank_fields() {
    let mut lib = LibraryManager::open_in_memory(LibraryConfig::default()).unwrap();
    let imported = lib
        .import_track(Path::new("/music/gone.flac"), &TrackMetadata::default())
        .unwrap();
    let id = imported.source.id().clone();

    lib.update_track_metadata(
        &id,
        TrackMetadataEdit {
            title: Some("  ".into()),
            artist: None,
            album: None,
            genre: None,
            bpm: None,
            key: Some("8A".into()),
            isrc: Some("  USRC1  ".into()),
            ..TrackMetadataEdit::default()
        },
    )
    .unwrap();

    let fetched = lib.get_track(&id).unwrap().unwrap();
    let metadata = fetched.metadata();
    assert_eq!(metadata.key.as_deref(), Some("Am"), "Camelot normalized");
    assert_eq!(metadata.title, None, "whitespace-only clears the field");
    assert_eq!(metadata.isrc.as_deref(), Some("USRC1"), "trimmed");
}

#[test]
fn update_track_metadata_rejects_invalid_bpm() {
    let mut lib = LibraryManager::open_in_memory(LibraryConfig::default()).unwrap();
    let imported = lib
        .import_track(Path::new("/music/gone.flac"), &TrackMetadata::default())
        .unwrap();
    let id = imported.source.id().clone();

    for invalid in [0.0, -5.0, f64::NAN, f64::INFINITY] {
        let err = lib
            .update_track_metadata(
                &id,
                TrackMetadataEdit {
                    title: None,
                    artist: None,
                    album: None,
                    genre: None,
                    bpm: Some(invalid),
                    key: None,
                    isrc: None,
                    ..TrackMetadataEdit::default()
                },
            )
            .expect_err("invalid BPM must be an error, not a silent clear");
        assert!(
            format!("{err}").contains("invalid BPM"),
            "unexpected error: {err}"
        );
    }

    // None still clears the column — only a non-None invalid value errors.
    lib.update_track_metadata(&id, TrackMetadataEdit::default())
        .unwrap();
    let fetched = lib.get_track(&id).unwrap().unwrap();
    assert_eq!(fetched.metadata().bpm, None);
}

#[test]
fn prepare_track_for_playback_reuses_cached_decode() {
    let dir = tempfile::tempdir().unwrap();
    let wav = dir.path().join("track.wav");
    write_analysis_wav(&wav);

    let library = Mutex::new(LibraryManager::open_in_memory(LibraryConfig::default()).unwrap());
    let track_id = {
        let lib = library.lock().unwrap();
        lib.import_file_path(&wav).unwrap().id().clone()
    };

    let first = LibraryManager::prepare_track_for_playback(&library, &track_id).unwrap();
    let second = LibraryManager::prepare_track_for_playback(&library, &track_id).unwrap();

    assert_eq!(first.track_id, track_id);
    assert_eq!(second.track_id, track_id);
    assert!(std::sync::Arc::ptr_eq(&first.audio, &second.audio));
}

#[test]
fn clear_waveform_cache_drops_decode_cache() {
    let dir = tempfile::tempdir().unwrap();
    let wav = dir.path().join("track.wav");
    write_analysis_wav(&wav);

    let library = Mutex::new(LibraryManager::open_in_memory(LibraryConfig::default()).unwrap());
    let track_id = {
        let lib = library.lock().unwrap();
        lib.import_file_path(&wav).unwrap().id().clone()
    };

    let first = LibraryManager::prepare_track_for_playback(&library, &track_id).unwrap();
    {
        let lib = library.lock().unwrap();
        assert!(lib.decode_cache.lock().unwrap().contains(&track_id));
        lib.clear_waveform_cache().unwrap();
        assert_eq!(lib.decode_cache.lock().unwrap().len(), 0);
    }
    let second = LibraryManager::prepare_track_for_playback(&library, &track_id).unwrap();
    assert!(!std::sync::Arc::ptr_eq(&first.audio, &second.audio));
}

#[test]
fn compute_waveform_window_from_decode_cache() {
    let dir = tempfile::tempdir().unwrap();
    let wav = dir.path().join("track.wav");
    write_analysis_wav(&wav);

    let library = Mutex::new(LibraryManager::open_in_memory(LibraryConfig::default()).unwrap());
    let track_id = {
        let lib = library.lock().unwrap();
        lib.import_file_path(&wav).unwrap().id().clone()
    };

    LibraryManager::prepare_track_for_playback(&library, &track_id).unwrap();
    let (peaks, start_ms, end_ms) =
        LibraryManager::compute_waveform_window(&library, &track_id, -1_000, 500, 64).unwrap();
    assert_eq!(start_ms, 0);
    assert_eq!(end_ms, 500);
    assert_eq!(peaks.len(), 64);
    assert!(peaks.iter().any(|p| p.low + p.mid + p.high > 0.0));
}

/// Mirror of the UI's L1 expansion: a later crop that starts mid-track must
/// leave the buckets covering the same source frames untouched, and the
/// track-wide reference must be computed once and cached with the decode.
#[test]
fn compute_waveform_window_shares_one_track_reference() {
    let dir = tempfile::tempdir().unwrap();
    let wav = dir.path().join("stepped.wav");
    write_stepped_wav(&wav, 48_000, 48_000 * 3 + 2_400);

    let library = Mutex::new(LibraryManager::open_in_memory(LibraryConfig::default()).unwrap());
    let track_id = {
        let lib = library.lock().unwrap();
        lib.import_file_path(&wav).unwrap().id().clone()
    };
    LibraryManager::prepare_track_for_playback(&library, &track_id).unwrap();

    let cached_peak = |library: &Mutex<LibraryManager>| {
        let lib = library.lock().unwrap();
        let mut cache = lib.decode_cache.lock().unwrap();
        cache
            .get_for_waveform(&track_id)
            .and_then(|entry| entry.waveform_peak.get().copied())
    };

    let (first, start, end) =
        LibraryManager::compute_waveform_window(&library, &track_id, 0, 2_000, 2_000).unwrap();
    assert_eq!((start, end), (0, 2_000));
    assert_eq!(first.len(), 2_000);
    let reference = cached_peak(&library).expect("first request initializes the reference");
    assert!(reference > 0.0);

    let (second, start, end) =
        LibraryManager::compute_waveform_window(&library, &track_id, 1_000, 3_000, 2_000).unwrap();
    assert_eq!((start, end), (1_000, 3_000));
    assert_eq!(second.len(), 2_000);

    // 48 frames per bucket in both crops, so the second crop's buckets are the
    // first crop's shifted by 1000.
    for index in 0..1_000 {
        let a = first[1_000 + index];
        let b = second[index];
        assert!(
            (a.low - b.low).abs() <= 1e-6
                && (a.mid - b.mid).abs() <= 1e-6
                && (a.high - b.high).abs() <= 1e-6,
            "shared bucket {index} moved: {a:?} vs {b:?}"
        );
    }
    assert_eq!(
        audio_core::peaks_to_rgb_bytes(&first[1_000..], audio_core::WaveformChannelMode::Mono),
        audio_core::peaks_to_rgb_bytes(&second[..1_000], audio_core::WaveformChannelMode::Mono),
        "packed detail bytes must not move between crops"
    );

    // Repeated requests reuse the cached scalar instead of recomputing it.
    let _ = LibraryManager::compute_waveform_window(&library, &track_id, 500, 1_500, 512).unwrap();
    assert_eq!(cached_peak(&library), Some(reference));
}

#[test]
fn compute_waveform_window_rejects_out_of_range_buckets() {
    let library = Mutex::new(LibraryManager::open_in_memory(LibraryConfig::default()).unwrap());
    let id = TrackId::new("missing");
    let zero = LibraryManager::compute_waveform_window(&library, &id, 0, 100, 0).unwrap_err();
    assert!(
        zero.to_string().contains("bucket"),
        "zero buckets should fail validation, got {zero}"
    );
    let huge = LibraryManager::compute_waveform_window(
        &library,
        &id,
        0,
        100,
        audio_core::MAX_WAVEFORM_BUCKETS + 1,
    )
    .unwrap_err();
    assert!(
        huge.to_string().contains("bucket"),
        "oversized buckets should fail validation, got {huge}"
    );
}

#[test]
#[cfg(feature = "analysis")]
fn prepare_track_for_playback_does_not_require_waveform() {
    let dir = tempfile::tempdir().unwrap();
    let wav = dir.path().join("track.wav");
    write_analysis_wav(&wav);

    let library = Mutex::new(LibraryManager::open_in_memory(LibraryConfig::default()).unwrap());
    let track_id = {
        let lib = library.lock().unwrap();
        lib.import_file_path(&wav).unwrap().id().clone()
    };

    assert!(library
        .lock()
        .unwrap()
        .get_track_waveform_overview(&track_id)
        .unwrap()
        .is_none());

    let prepared = LibraryManager::prepare_track_for_playback(&library, &track_id).unwrap();
    assert_eq!(prepared.track_id, track_id);
    assert!(prepared.loudness_lufs.is_some());
    assert!(library
        .lock()
        .unwrap()
        .get_track_waveform_overview(&track_id)
        .unwrap()
        .is_none());

    LibraryManager::ensure_track_waveform(&library, &track_id).unwrap();
    assert!(library
        .lock()
        .unwrap()
        .get_track_waveform_overview(&track_id)
        .unwrap()
        .is_some());
}

#[cfg(feature = "analysis")]
fn write_tiny_stem_mp4(dir: &Path) -> PathBuf {
    use codec::{encode_stem_mp4, StemAtom, StemMuxFormat};

    let rate: u32 = 48_000;
    let frames = (rate / 10) as usize;
    let tone = |amp: f32| -> Vec<f32> {
        (0..frames * 2)
            .map(|i| amp * ((i / 2) as f32 * 0.01).sin())
            .collect()
    };
    let mix = tone(0.1);
    let stems = [tone(0.2), tone(0.3), tone(0.4), tone(0.5)];
    let path = dir.join("fixture.stem.mp4");
    encode_stem_mp4(
        &path,
        StemMuxFormat::Opus,
        rate,
        &mix,
        [&stems[0], &stems[1], &stems[2], &stems[3]],
        &StemAtom::default_ni(),
    )
    .unwrap();
    path
}

#[cfg(feature = "analysis")]
#[test]
fn import_and_prepare_native_stem_file() {
    let dir = tempfile::tempdir().unwrap();
    let stem_path = write_tiny_stem_mp4(dir.path());
    let library = Mutex::new(LibraryManager::open_in_memory(LibraryConfig::default()).unwrap());

    let prepared = LibraryManager::prepare_file_path_for_playback(&library, &stem_path).unwrap();
    assert!(prepared.stems.is_some());
    assert!(prepared.audio.samples.len() > 1_000);
    let stems = prepared.stems.unwrap();
    assert_eq!(stems.len(), 4);
    assert!(stems[0].source_id.ends_with("#drums"));
}

#[cfg(feature = "analysis")]
#[test]
fn import_file_path_accepts_native_stem_file() {
    let dir = tempfile::tempdir().unwrap();
    let stem_path = write_tiny_stem_mp4(dir.path());
    let lib = LibraryManager::open_in_memory(LibraryConfig::default()).unwrap();
    let track = lib.import_file_path(&stem_path).unwrap();
    assert_eq!(track.file().unwrap().path(), stem_path.as_path());
}

#[cfg(feature = "analysis")]
#[test]
fn collect_audio_files_includes_native_stem_file() {
    let dir = tempfile::tempdir().unwrap();
    let stem_path = write_tiny_stem_mp4(dir.path());
    write_minimal_wav(&dir.path().join("plain.wav"));

    let files = collect_audio_files(dir.path(), false).unwrap();
    assert_eq!(files.len(), 2);
    assert!(files.iter().any(|path| path == &stem_path));
}

#[cfg(feature = "analysis")]
fn matching_stem_fingerprint(source: &Path) -> String {
    let meta = std::fs::metadata(source).unwrap();
    let mtime = meta
        .modified()
        .unwrap()
        .duration_since(std::time::UNIX_EPOCH)
        .unwrap()
        .as_secs();
    format!("v1:{}:{}:{}:48000:2:0", source.display(), mtime, meta.len())
}

#[cfg(feature = "analysis")]
#[test]
fn prepare_resolves_stem_cache_hit() {
    let dir = tempfile::tempdir().unwrap();
    let wav = dir.path().join("track.wav");
    write_analysis_wav(&wav);
    let cache_path = write_tiny_stem_mp4(dir.path());

    let mut lib = LibraryManager::open_in_memory(LibraryConfig::default()).unwrap();
    let buses = LibraryBuses::new();
    lib.set_buses(buses);

    let library = Mutex::new(lib);
    let track_id = {
        let lib = library.lock().unwrap();
        lib.import_file_path(&wav).unwrap().id().clone()
    };
    {
        let lib = library.lock().unwrap();
        stems::upsert_track_stems(
            &lib.db,
            &track_id,
            &TrackStemsInfo {
                backend: "htdemucs_mixxx_v1".into(),
                source_fingerprint: matching_stem_fingerprint(&wav),
                format: "opus".into(),
                sample_rate: 48_000,
                path: cache_path,
                generated_at: "1".into(),
            },
        )
        .unwrap();
    }

    let prepared = LibraryManager::prepare_track_for_playback(&library, &track_id).unwrap();
    assert!(prepared.stems.is_some());
    assert!(prepared.audio.samples.len() > 1_000);
}

#[cfg(feature = "analysis")]
#[test]
fn prepare_discards_fingerprint_mismatched_stem_cache() {
    // Deck load always consults the stem cache now, so a cache whose
    // fingerprint no longer matches the source file must be discarded and
    // playback must fall back to the original. Assert the discard itself,
    // not just the absent stems, so this cannot silently start passing for
    // a different reason.
    let dir = tempfile::tempdir().unwrap();
    let wav = dir.path().join("track.wav");
    write_analysis_wav(&wav);
    let cache_path = write_tiny_stem_mp4(dir.path());

    let library = Mutex::new(LibraryManager::open_in_memory(LibraryConfig::default()).unwrap());
    let track_id = {
        let lib = library.lock().unwrap();
        lib.import_file_path(&wav).unwrap().id().clone()
    };
    {
        let lib = library.lock().unwrap();
        stems::upsert_track_stems(
            &lib.db,
            &track_id,
            &TrackStemsInfo {
                backend: "htdemucs_mixxx_v1".into(),
                // Deliberately not `matching_stem_fingerprint(&wav)`.
                source_fingerprint: "fp".into(),
                format: "opus".into(),
                sample_rate: 48_000,
                path: cache_path.clone(),
                generated_at: "1".into(),
            },
        )
        .unwrap();
    }

    let prepared = LibraryManager::prepare_track_for_playback(&library, &track_id).unwrap();
    assert!(prepared.stems.is_none());

    // The stale row and its file are dropped, so the next prepare does not
    // retry the same decode.
    {
        let lib = library.lock().unwrap();
        assert!(!stems::has_track_stems(&lib.db, &track_id).unwrap());
    }
    assert!(!cache_path.is_file(), "stale stem file left on disk");
}

#[cfg(feature = "analysis")]
#[test]
fn prepare_corrupt_stem_cache_falls_back_to_original() {
    let dir = tempfile::tempdir().unwrap();
    let wav = dir.path().join("track.wav");
    write_analysis_wav(&wav);
    let corrupt = dir.path().join("bad.stem.mp4");
    std::fs::write(&corrupt, b"not a stem file").unwrap();

    let mut lib = LibraryManager::open_in_memory(LibraryConfig::default()).unwrap();
    let buses = LibraryBuses::new();
    lib.set_buses(buses);

    let library = Mutex::new(lib);
    let track_id = {
        let lib = library.lock().unwrap();
        lib.import_file_path(&wav).unwrap().id().clone()
    };
    {
        let lib = library.lock().unwrap();
        stems::upsert_track_stems(
            &lib.db,
            &track_id,
            &TrackStemsInfo {
                backend: "htdemucs_mixxx_v1".into(),
                source_fingerprint: matching_stem_fingerprint(&wav),
                format: "opus".into(),
                sample_rate: 48_000,
                path: corrupt,
                generated_at: "1".into(),
            },
        )
        .unwrap();
    }

    let prepared = LibraryManager::prepare_track_for_playback(&library, &track_id).unwrap();
    assert!(prepared.stems.is_none());
    assert!(library
        .lock()
        .unwrap()
        .get_track_stems(&track_id)
        .unwrap()
        .is_none());
    assert!(prepared.audio.samples.len() > 1_000);
}

#[test]
fn lookup_file_track_at_path_finds_imported_track() {
    let dir = tempfile::tempdir().unwrap();
    let wav = dir.path().join("track.wav");
    write_minimal_wav(&wav);

    let lib = LibraryManager::open_in_memory(LibraryConfig::default()).unwrap();
    let track = lib.import_file_path(&wav).unwrap();

    let found = lib.lookup_file_track_at_path(&wav).unwrap().unwrap();
    assert_eq!(found.id(), track.id());
}

#[test]
fn add_collection_and_sync() {
    let dir = tempfile::tempdir().unwrap();
    let nested = dir.path().join("house");
    std::fs::create_dir_all(&nested).unwrap();
    write_minimal_wav(&dir.path().join("a.wav"));
    write_minimal_wav(&nested.join("b.wav"));
    std::fs::write(dir.path().join("readme.txt"), b"nope").unwrap();

    let mut lib = LibraryManager::open_in_memory(LibraryConfig::default()).unwrap();
    let folder = lib
        .add_collection(&NewCollection::folder_named(dir.path(), "Music"))
        .unwrap();
    assert_eq!(folder.collection_type(), CollectionType::Folder);
    assert_eq!(folder.name, "Music");

    let report = lib.sync_collection(Some(&folder.id)).unwrap();
    assert_eq!(report.added, 2);

    let tracks = lib.list_collection_tracks(&folder.id).unwrap();
    assert_eq!(tracks.len(), 2);
}

#[test]
fn resync_folder_counts_updated_not_added() {
    let dir = tempfile::tempdir().unwrap();
    write_minimal_wav(&dir.path().join("a.wav"));

    let mut lib = LibraryManager::open_in_memory(LibraryConfig::default()).unwrap();
    let folder = lib
        .add_collection(&NewCollection::folder_named(dir.path(), "Music"))
        .unwrap();

    let first = lib.sync_collection(Some(&folder.id)).unwrap();
    assert_eq!(first.added, 1);
    assert_eq!(first.updated, 0);

    let second = lib.sync_collection(Some(&folder.id)).unwrap();
    assert_eq!(second.added, 0);
    assert_eq!(second.updated, 1);
}

#[test]
fn non_recursive_folder_collection_hides_already_indexed_nested_tracks() {
    let dir = tempfile::tempdir().unwrap();
    write_minimal_wav(&dir.path().join("a.wav"));
    let nested = dir.path().join("nested");
    std::fs::create_dir(&nested).unwrap();
    write_minimal_wav(&nested.join("b.wav"));

    let mut lib = LibraryManager::open_in_memory(LibraryConfig::default()).unwrap();
    // The nested track is already in the library through another collection.
    let deep = lib
        .add_collection(&NewCollection::folder_scan(&nested, true))
        .unwrap();
    lib.sync_collection(Some(&deep.id)).unwrap();

    let shallow = lib
        .add_collection(&NewCollection::folder_scan(dir.path(), false))
        .unwrap();
    let report = lib.sync_collection(Some(&shallow.id)).unwrap();
    assert_eq!(report.added, 1);

    let tracks = lib.list_collection_tracks(&shallow.id).unwrap();
    assert_eq!(
        tracks.len(),
        1,
        "a non-recursive collection must not list nested tracks: {tracks:?}"
    );
}

#[test]
fn folder_membership_ignores_siblings_that_differ_only_in_case() {
    let dir = tempfile::tempdir().unwrap();
    // The library canonicalizes the folder it stores, so the paths under
    // test have to be canonical too (a tempdir can sit behind a symlink).
    let base = dir.path().canonicalize().unwrap();
    // A case-insensitive filesystem cannot hold both directories, so there
    // is nothing to tell apart there.
    let probe = base.join("CaseProbe");
    std::fs::create_dir(&probe).unwrap();
    if base.join("caseprobe").exists() {
        std::fs::remove_dir(&probe).unwrap();
        return;
    }
    std::fs::remove_dir(&probe).unwrap();

    let set = base.join("Set");
    let upper = set.join("Music");
    let lower = set.join("music");
    std::fs::create_dir_all(&upper).unwrap();
    std::fs::create_dir_all(&lower).unwrap();
    write_minimal_wav(&upper.join("a.wav"));
    write_minimal_wav(&lower.join("b.wav"));

    for recursive in [false, true] {
        let mut lib = LibraryManager::open_in_memory(LibraryConfig::default()).unwrap();
        let collection = lib
            .add_collection(&NewCollection::folder_scan(&upper, recursive))
            .unwrap();
        lib.sync_collection(Some(&collection.id)).unwrap();

        let tracks = lib.list_collection_tracks(&collection.id).unwrap();
        assert_eq!(
            tracks.len(),
            1,
            "a sibling that differs only in case is not a member (recursive: {recursive}): {tracks:?}"
        );
        assert!(tracks[0].file().unwrap().path().starts_with(&upper));
    }
}

#[test]
fn adding_a_second_collection_for_the_same_folder_is_rejected() {
    let dir = tempfile::tempdir().unwrap();
    write_minimal_wav(&dir.path().join("a.wav"));

    let mut lib = LibraryManager::open_in_memory(LibraryConfig::default()).unwrap();
    let first = lib
        .add_collection(&NewCollection::folder_scan(dir.path(), true))
        .unwrap();

    let error = lib
        .add_collection(&NewCollection::folder_scan(dir.path(), false))
        .expect_err("a folder can only back one collection");
    assert!(
        error.to_string().contains("already exists"),
        "unexpected error: {error}"
    );

    // The existing collection keeps its own scan mode and stays the only one.
    let collections = lib.list_collections().unwrap();
    assert_eq!(collections.len(), 1);
    assert_eq!(collections[0].id, first.id);
    assert_eq!(
        collections[0].config,
        CollectionConfig::Folder {
            fs_path: dir.path().canonicalize().unwrap(),
            scan_folder_tree: true,
        }
    );
}

#[test]
fn sync_collection_off_mutex_matches_in_process_sync() {
    use std::sync::Mutex;

    let dir = tempfile::tempdir().unwrap();
    write_minimal_wav(&dir.path().join("a.wav"));

    let direct = {
        let mut lib = LibraryManager::open_in_memory(LibraryConfig::default()).unwrap();
        let folder = lib
            .add_collection(&NewCollection::folder_named(dir.path(), "Music"))
            .unwrap();
        lib.sync_collection(Some(&folder.id)).unwrap()
    };

    let off_mutex = {
        let library = Mutex::new(LibraryManager::open_in_memory(LibraryConfig::default()).unwrap());
        let folder_id = {
            let mut lib = library.lock().unwrap();
            lib.add_collection(&NewCollection::folder_named(dir.path(), "Music"))
                .unwrap()
                .id
        };
        LibraryManager::sync_collection_off_mutex(&library, Some(&folder_id)).unwrap()
    };

    assert_eq!(direct.added, off_mutex.added);
    assert_eq!(direct.updated, off_mutex.updated);
    assert_eq!(direct.skipped, off_mutex.skipped);
    assert_eq!(direct.failed, off_mutex.failed);
}

#[test]
#[cfg(feature = "analysis")]
fn analyze_track_off_mutex_does_not_recreate_deleted_track() {
    use std::sync::Mutex;

    let dir = tempfile::tempdir().unwrap();
    let wav = dir.path().join("a.wav");
    write_minimal_wav(&wav);

    let lib = LibraryManager::open_in_memory(LibraryConfig::default()).unwrap();
    let track = lib.import_file_path(&wav).unwrap();
    let id = track.id().clone();
    let library = Mutex::new(lib);

    let path = {
        let lib = library.lock().unwrap();
        lib.get_track(&id)
            .unwrap()
            .unwrap()
            .file()
            .unwrap()
            .path()
            .to_path_buf()
    };

    let options = AnalyzeTrackOptions {
        force: true,
        analysis_duration: AnalysisDurationMode::Fast,
        cue_threshold_db: None,
    };
    let _computed = compute_file_analysis(&path, options).unwrap();

    {
        let lib = library.lock().unwrap();
        lib.store().delete_track(&id).unwrap();
        assert!(!lib.store().track_exists(&id).unwrap());
        assert!(matches!(
            lib.ensure_track_still_at_path(&id, &path),
            Err(LibraryError::NotFound(_))
        ));
    }

    assert!(!library.lock().unwrap().store().track_exists(&id).unwrap());
}

#[test]
fn folder_scan_folder_tree_survives_db_round_trip() {
    let dir = tempfile::tempdir().unwrap();
    let nested = dir.path().join("house");
    std::fs::create_dir_all(&nested).unwrap();
    write_minimal_wav(&dir.path().join("a.wav"));
    write_minimal_wav(&nested.join("b.wav"));

    let db_path = dir.path().join("library.db");
    let folder_id = {
        let mut lib = LibraryManager::open(&db_path, LibraryConfig::default()).unwrap();
        let folder = lib
            .add_collection(&NewCollection {
                name: Some("Flat".into()),
                config: CollectionConfig::Folder {
                    fs_path: dir.path().to_path_buf(),
                    scan_folder_tree: false,
                },
            })
            .unwrap();
        folder.id.clone()
    };

    let mut lib = LibraryManager::open(&db_path, LibraryConfig::default()).unwrap();
    let loaded = lib.get_collection(&folder_id).unwrap().unwrap();
    let CollectionConfig::Folder {
        scan_folder_tree, ..
    } = loaded.config
    else {
        panic!("expected folder collection");
    };
    assert!(!scan_folder_tree);

    let report = lib.sync_collection(Some(&folder_id)).unwrap();
    assert_eq!(report.added, 1);
}

#[test]
fn playlist_membership_and_order() {
    let dir = tempfile::tempdir().unwrap();
    let a = dir.path().join("a.wav");
    let b = dir.path().join("b.wav");
    write_minimal_wav(&a);
    write_minimal_wav(&b);

    let mut lib = LibraryManager::open_in_memory(LibraryConfig::default()).unwrap();
    let ta = lib.import_file_path(&a).unwrap();
    let tb = lib.import_file_path(&b).unwrap();

    let pl = lib
        .add_collection(&NewCollection::playlist("Warmup", true))
        .unwrap();
    lib.add_collection_entry(&pl.id, ta.id(), None).unwrap();
    lib.add_collection_entry(&pl.id, tb.id(), None).unwrap();

    let tracks = lib.list_collection_tracks(&pl.id).unwrap();
    assert_eq!(tracks.len(), 2);
    assert_eq!(tracks[0].id(), ta.id());
    assert_eq!(tracks[1].id(), tb.id());

    let rows = lib.list_collection_entries(&pl.id).unwrap();
    let ta_row = rows
        .iter()
        .find(|row| row.track_id == *ta.id())
        .expect("ta row");
    let tb_row = rows
        .iter()
        .find(|row| row.track_id == *tb.id())
        .expect("tb row");
    lib.update_collection_entries(&pl.id, &[tb_row.id.clone(), ta_row.id.clone()])
        .unwrap();
    let tracks = lib.list_collection_tracks(&pl.id).unwrap();
    assert_eq!(tracks[0].id(), tb.id());
    assert_eq!(tracks[1].id(), ta.id());

    lib.remove_collection_entry(&pl.id, &ta_row.id).unwrap();
    assert_eq!(lib.list_collection_tracks(&pl.id).unwrap().len(), 1);
}

#[test]
fn collection_entries_with_sources_reports_missing_track() {
    let dir = tempfile::tempdir().unwrap();
    let wav = dir.path().join("a.wav");
    write_minimal_wav(&wav);

    let mut lib = LibraryManager::open_in_memory(LibraryConfig::default()).unwrap();
    let track = lib.import_file_path(&wav).unwrap();
    let pl = lib
        .add_collection(&NewCollection::playlist("Set", true))
        .unwrap();
    lib.add_collection_entry(&pl.id, track.id(), None).unwrap();
    lib.store().delete_track_row_only(track.id()).unwrap();

    let rows = lib.collection_entries_with_sources(&pl.id).unwrap();
    assert_eq!(rows.len(), 1);
    assert!(rows[0].1.is_none());
    assert_eq!(lib.list_collection_tracks(&pl.id).unwrap().len(), 0);
}

#[test]
fn sortable_playlist_allows_duplicate_tracks() {
    let dir = tempfile::tempdir().unwrap();
    let wav = dir.path().join("a.wav");
    write_minimal_wav(&wav);

    let mut lib = LibraryManager::open_in_memory(LibraryConfig::default()).unwrap();
    let track = lib.import_file_path(&wav).unwrap();
    let pl = lib
        .add_collection(&NewCollection::playlist("Set", true))
        .unwrap();
    lib.add_collection_entry(&pl.id, track.id(), None).unwrap();
    lib.add_collection_entry(&pl.id, track.id(), None).unwrap();

    let tracks = lib.list_collection_tracks(&pl.id).unwrap();
    assert_eq!(tracks.len(), 2);
    assert_eq!(tracks[0].id(), track.id());
    assert_eq!(tracks[1].id(), track.id());

    let rows = lib.list_collection_entries(&pl.id).unwrap();
    assert_eq!(rows.len(), 2);
    assert_ne!(rows[0].id, rows[1].id);
    lib.remove_collection_entry(&pl.id, &rows[0].id).unwrap();
    assert_eq!(lib.list_collection_tracks(&pl.id).unwrap().len(), 1);
}

#[test]
fn unsortable_playlist_rejects_reorder() {
    let dir = tempfile::tempdir().unwrap();
    let wav = dir.path().join("x.wav");
    write_minimal_wav(&wav);

    let mut lib = LibraryManager::open_in_memory(LibraryConfig::default()).unwrap();
    let track = lib.import_file_path(&wav).unwrap();
    let pl = lib
        .add_collection(&NewCollection::playlist("Crate", false))
        .unwrap();
    lib.add_collection_entry(&pl.id, track.id(), None).unwrap();

    let rows = lib.list_collection_entries(&pl.id).unwrap();
    let err = lib
        .update_collection_entries(&pl.id, &[rows[0].id.clone()])
        .unwrap_err();
    assert!(matches!(err, LibraryError::Unsupported(_)));
}

#[test]
fn update_collection_sortable() {
    let dir = tempfile::tempdir().unwrap();
    let a = dir.path().join("a.wav");
    let b = dir.path().join("b.wav");
    write_minimal_wav(&a);
    write_minimal_wav(&b);

    let mut lib = LibraryManager::open_in_memory(LibraryConfig::default()).unwrap();
    let ta = lib.import_file_path(&a).unwrap();
    let tb = lib.import_file_path(&b).unwrap();
    let pl = lib
        .add_collection(&NewCollection::playlist("Set", false))
        .unwrap();
    lib.add_collection_entry(&pl.id, ta.id(), None).unwrap();
    lib.add_collection_entry(&pl.id, tb.id(), None).unwrap();

    lib.update_collection(&pl.id, &UpdateCollection::sortable(true))
        .unwrap();
    let pl = lib.get_collection(&pl.id).unwrap().unwrap();
    assert!(pl.sortable());
    let rows = lib.list_collection_entries(&pl.id).unwrap();
    let tb_row = rows
        .iter()
        .find(|row| row.track_id == *tb.id())
        .expect("tb row");
    let ta_row = rows
        .iter()
        .find(|row| row.track_id == *ta.id())
        .expect("ta row");
    lib.update_collection_entries(&pl.id, &[tb_row.id.clone(), ta_row.id.clone()])
        .unwrap();

    lib.update_collection(&pl.id, &UpdateCollection::sortable(false))
        .unwrap();
    let rows = lib.list_collection_entries(&pl.id).unwrap();
    let err = lib
        .update_collection_entries(
            &pl.id,
            &rows.iter().map(|row| row.id.clone()).collect::<Vec<_>>(),
        )
        .unwrap_err();
    assert!(matches!(err, LibraryError::Unsupported(_)));
}

#[cfg(unix)]
#[test]
fn collect_audio_files_skips_symlink_outside_root() {
    let dir = tempfile::tempdir().unwrap();
    let outside = tempfile::tempdir().unwrap();
    write_minimal_wav(&outside.path().join("secret.wav"));
    write_minimal_wav(&dir.path().join("inside.wav"));
    std::os::unix::fs::symlink(
        outside.path().join("secret.wav"),
        dir.path().join("link.wav"),
    )
    .unwrap();

    let files = collect_audio_files(dir.path(), false).unwrap();
    assert_eq!(files.len(), 1);
    assert!(files[0].ends_with("inside.wav"));
}

#[test]
fn sortable_to_unsortable_dedupes_duplicate_tracks() {
    let dir = tempfile::tempdir().unwrap();
    let wav = dir.path().join("a.wav");
    write_minimal_wav(&wav);

    let mut lib = LibraryManager::open_in_memory(LibraryConfig::default()).unwrap();
    let track = lib.import_file_path(&wav).unwrap();
    let pl = lib
        .add_collection(&NewCollection::playlist("Set", true))
        .unwrap();
    lib.add_collection_entry(&pl.id, track.id(), None).unwrap();
    lib.add_collection_entry(&pl.id, track.id(), None).unwrap();
    assert_eq!(lib.list_collection_entries(&pl.id).unwrap().len(), 2);

    lib.update_collection(&pl.id, &UpdateCollection::sortable(false))
        .unwrap();
    let rows = lib.list_collection_entries(&pl.id).unwrap();
    assert_eq!(rows.len(), 1);
    assert_eq!(rows[0].track_id, *track.id());
    assert!(rows[0].position.is_none());
}

/// In-memory library with one folder collection synced from `path`.
fn library_with_synced_folder(path: &Path) -> (LibraryManager, Collection) {
    let mut lib = LibraryManager::open_in_memory(LibraryConfig::default()).unwrap();
    let folder = lib.add_collection(&NewCollection::folder(path)).unwrap();
    lib.sync_collection(Some(&folder.id)).unwrap();
    (lib, folder)
}

#[test]
fn delete_playlist_removes_unreferenced_tracks() {
    let dir = tempfile::tempdir().unwrap();
    let wav = dir.path().join("gone.wav");
    write_minimal_wav(&wav);

    let mut lib = LibraryManager::open_in_memory(LibraryConfig::default()).unwrap();
    let track = lib.import_file_path(&wav).unwrap();
    let pl = lib
        .add_collection(&NewCollection::playlist("Temp", true))
        .unwrap();
    lib.add_collection_entry(&pl.id, track.id(), None).unwrap();
    lib.delete_collection(&pl.id).unwrap();

    assert!(lib.get_collection(&pl.id).unwrap().is_none());
    assert!(
        lib.get_track(track.id()).unwrap().is_none(),
        "the playlist was the only reference"
    );
}

#[test]
fn delete_folder_removes_unreferenced_tracks() {
    let dir = tempfile::tempdir().unwrap();
    write_minimal_wav(&dir.path().join("t.wav"));

    let (mut lib, folder) = library_with_synced_folder(dir.path());
    let track_id = lib.list_collection_tracks(&folder.id).unwrap()[0]
        .id()
        .clone();

    lib.delete_collection(&folder.id).unwrap();
    assert!(
        lib.get_track(&track_id).unwrap().is_none(),
        "the folder was the only reference"
    );
}

#[test]
fn delete_folder_removes_tracks_across_id_chunks() {
    let dir = tempfile::tempdir().unwrap();
    for i in 0..501 {
        write_minimal_wav(&dir.path().join(format!("t{i}.wav")));
    }

    let (mut lib, folder) = library_with_synced_folder(dir.path());
    let tracks = lib.list_collection_tracks(&folder.id).unwrap();
    assert_eq!(tracks.len(), 501);

    lib.delete_collection(&folder.id).unwrap();
    for track in tracks {
        assert!(
            lib.get_track(track.id()).unwrap().is_none(),
            "orphan cleanup must cover every id chunk"
        );
    }
}

#[test]
fn store_bulk_track_helpers_cover_empty_and_chunked_ids() {
    let dir = tempfile::tempdir().unwrap();
    let mut lib = LibraryManager::open_in_memory(LibraryConfig::default()).unwrap();
    let mut ids = Vec::new();
    for i in 0..501 {
        let path = dir.path().join(format!("chunk{i}.wav"));
        write_minimal_wav(&path);
        ids.push(lib.import_file_path(&path).unwrap().id().clone());
    }

    // Empty inputs are no-ops.
    assert!(lib
        .store()
        .playlist_linked_track_ids(&[])
        .unwrap()
        .is_empty());
    lib.store().delete_tracks(&[]).unwrap();
    assert_eq!(lib.store().get_tracks_by_ids(&ids).unwrap().len(), 501);

    // A set spanning the chunk boundary keeps only playlist-linked ids.
    let playlist = lib
        .add_collection(&NewCollection::playlist("Keep", true))
        .unwrap();
    for id in ids.iter().take(3) {
        lib.add_collection_entry(&playlist.id, id, None).unwrap();
    }
    assert_eq!(
        lib.store().playlist_linked_track_ids(&ids).unwrap().len(),
        3
    );

    // Chunked deletes remove every row, including the linked subset (cascade).
    lib.store().delete_tracks(&ids).unwrap();
    assert!(lib.store().get_tracks_by_ids(&ids).unwrap().is_empty());
}

#[test]
fn delete_collection_keeps_track_referenced_by_a_playlist() {
    let dir = tempfile::tempdir().unwrap();
    write_minimal_wav(&dir.path().join("shared.wav"));

    let (mut lib, folder) = library_with_synced_folder(dir.path());
    let track_id = lib.list_collection_tracks(&folder.id).unwrap()[0]
        .id()
        .clone();
    let pl = lib
        .add_collection(&NewCollection::playlist("Keep", true))
        .unwrap();
    lib.add_collection_entry(&pl.id, &track_id, None).unwrap();

    lib.delete_collection(&folder.id).unwrap();
    assert!(
        lib.get_track(&track_id).unwrap().is_some(),
        "the playlist still references the track"
    );

    lib.delete_collection(&pl.id).unwrap();
    assert!(lib.get_track(&track_id).unwrap().is_none());
}

#[test]
fn delete_folder_keeps_track_covered_by_another_folder() {
    let dir = tempfile::tempdir().unwrap();
    let sub = dir.path().join("sub");
    std::fs::create_dir(&sub).unwrap();
    write_minimal_wav(&sub.join("t.wav"));

    let (mut lib, parent) = library_with_synced_folder(dir.path());
    let child = lib.add_collection(&NewCollection::folder(&sub)).unwrap();
    lib.sync_collection(Some(&child.id)).unwrap();
    let track_id = lib.list_collection_tracks(&child.id).unwrap()[0]
        .id()
        .clone();

    lib.delete_collection(&parent.id).unwrap();
    assert!(
        lib.get_track(&track_id).unwrap().is_some(),
        "the child folder still covers the track"
    );

    lib.delete_collection(&child.id).unwrap();
    assert!(lib.get_track(&track_id).unwrap().is_none());
}

#[test]
#[cfg(feature = "analysis")]
fn collection_analyze_targets_skips_tagged_and_analyzed() {
    let dir = tempfile::tempdir().unwrap();
    write_minimal_wav(&dir.path().join("plain.wav"));
    write_minimal_wav(&dir.path().join("tagged.wav"));
    write_minimal_wav(&dir.path().join("done.wav"));

    let (lib, folder) = library_with_synced_folder(dir.path());

    // Stamp BPM on one track (as file tags would) and mark another as analyzed.
    for track in lib.list_collection_tracks(&folder.id).unwrap() {
        let path = track.file().unwrap().path().to_path_buf();
        let name = path.file_name().and_then(|n| n.to_str()).unwrap_or("");
        if name == "tagged.wav" {
            let mut metadata = track.metadata().clone();
            metadata.bpm = Some(128.0);
            lib.upsert_file_source(&path, &metadata).unwrap();
        }
    }
    let done_path = dir.path().join("done.wav");
    let done_id = lib.import_file_path(&done_path).unwrap().id().clone();
    let mut completed = detector_fixture(&done_path, 117.0, "F#m", false);
    completed.analysis.bpm = None;
    completed.analysis.key = None;
    completed.analysis.beat_grid = None;
    persist_analysis_result(&lib.db, &done_id, &completed).unwrap();
    assert!(lib.store().has_completed_analysis(&done_id).unwrap());

    let mut targets = lib
        .collection_analyze_targets(&folder.id, false)
        .unwrap()
        .into_iter()
        .map(|id| id.as_str().to_string())
        .collect::<Vec<_>>();
    targets.sort();
    assert_eq!(targets.len(), 1);
    assert!(targets[0].ends_with("plain.wav"), "{targets:?}");

    // Force re-includes every file track.
    let forced = lib.collection_analyze_targets(&folder.id, true).unwrap();
    assert_eq!(forced.len(), 3);
}

#[test]
#[cfg(feature = "analysis")]
fn replaygain_loudness_replaces_measured_loudness() {
    let loudness = preferred_loudness_lufs(Some(-12.0), Some(3.2));
    assert_eq!(loudness, Some(-21.2));
    assert_eq!(preferred_loudness_lufs(Some(-12.0), None), Some(-12.0));
}

#[test]
#[cfg(feature = "analysis")]
fn analyze_track_persists_track_analysis() {
    let dir = tempfile::tempdir().unwrap();
    let wav = dir.path().join("song.wav");
    write_analysis_wav(&wav);

    let mut lib = LibraryManager::open_in_memory(LibraryConfig::default()).unwrap();
    let track = lib.import_file_path(&wav).unwrap();
    lib.analyze_track(track.id(), AnalyzeTrackOptions::default())
        .unwrap();

    assert!(lib.store().has_completed_analysis(track.id()).unwrap());
    assert_eq!(audit_rows(&lib, track.id()).len(), 1);
    assert!(lib.track_loudness_lufs(track.id()).unwrap().is_some());
}

#[test]
#[cfg(feature = "analysis")]
fn prepare_ensures_playback_analysis_without_waveform() {
    let dir = tempfile::tempdir().unwrap();
    let wav = dir.path().join("song.wav");
    write_analysis_wav(&wav);

    let lib = LibraryManager::open_in_memory(LibraryConfig::default()).unwrap();
    let track = lib.import_file_path(&wav).unwrap();
    let track_id = track.id().clone();
    assert!(lib.needs_playback_analysis(&track_id).unwrap());

    let library = Mutex::new(lib);
    let prepared = LibraryManager::prepare_track_for_playback(&library, &track_id).unwrap();
    assert!(prepared.loudness_lufs.is_some());
    {
        let lib = library.lock().unwrap();
        assert!(!lib.needs_playback_analysis(&track_id).unwrap());
        assert!(lib
            .get_track_waveform_overview(&track_id)
            .unwrap()
            .is_none());
    }
    let again = LibraryManager::prepare_track_for_playback(&library, &track_id).unwrap();
    assert_eq!(again.loudness_lufs, prepared.loudness_lufs);
}

#[test]
#[cfg(feature = "analysis")]
fn ensure_track_analysis_fills_missing_loudness() {
    let dir = tempfile::tempdir().unwrap();
    let wav = dir.path().join("song.wav");
    write_analysis_wav(&wav);

    let lib = LibraryManager::open_in_memory(LibraryConfig::default()).unwrap();
    let track = lib.import_file_path(&wav).unwrap();
    let track_id = track.id().clone();
    // Simulate tags with BPM/key but no analysis loudness yet.
    lib.upsert_file_source(
        &wav,
        &TrackMetadata {
            title: Some("song".into()),
            bpm: Some(128.0),
            key: Some("Am".into()),
            duration_ms: Some(3_000),
            sample_rate: Some(48_000),
            channels: Some(1),
            ..TrackMetadata::default()
        },
    )
    .unwrap();
    assert!(lib.needs_playback_analysis(&track_id).unwrap());

    let library = Mutex::new(lib);
    LibraryManager::ensure_track_analysis(&library, &track_id).unwrap();
    let lib = library.lock().unwrap();
    assert!(!lib.needs_playback_analysis(&track_id).unwrap());
    assert!(lib.track_loudness_lufs(&track_id).unwrap().is_some());
    assert!(lib
        .get_track_waveform_overview(&track_id)
        .unwrap()
        .is_none());
}

#[test]
#[cfg(feature = "analysis")]
fn analyze_track_persists_waveform_overview() {
    let dir = tempfile::tempdir().unwrap();
    let wav = dir.path().join("song.wav");
    write_analysis_wav(&wav);

    let mut lib = LibraryManager::open_in_memory(LibraryConfig::default()).unwrap();
    let track = lib.import_file_path(&wav).unwrap();
    assert!(lib
        .get_track_waveform_overview(track.id())
        .unwrap()
        .is_none());

    lib.analyze_track(track.id(), AnalyzeTrackOptions::default())
        .unwrap();

    let overview = lib
        .get_track_waveform_overview(track.id())
        .unwrap()
        .expect("waveform overview should exist after analyze");
    assert_eq!(overview.overview_count, audio_core::OVERVIEW_SAMPLE_COUNT);
    assert_eq!(overview.peaks.len(), audio_core::OVERVIEW_SAMPLE_COUNT);

    // Idempotent: ensure after analyze must not fail or clear the overview.
    let track_id = track.id().clone();
    let library = Mutex::new(lib);
    LibraryManager::ensure_track_waveform(&library, &track_id).unwrap();
    assert!(library
        .lock()
        .unwrap()
        .get_track_waveform_overview(&track_id)
        .unwrap()
        .is_some());
}

#[test]
fn analyze_track_refreshes_from_file() {
    let dir = tempfile::tempdir().unwrap();
    let wav = dir.path().join("song.wav");
    write_analysis_wav(&wav);

    let mut lib = LibraryManager::open_in_memory(LibraryConfig::default()).unwrap();
    let track = lib.import_file_path(&wav).unwrap();
    let analyzed = lib
        .analyze_track(track.id(), AnalyzeTrackOptions::default())
        .unwrap();

    assert_eq!(analyzed.metadata().title.as_deref(), Some("song"));
    assert_eq!(
        analyzed.metadata().sample_rate,
        track.metadata().sample_rate
    );
}

#[test]
fn analyze_track_rejects_stream() {
    let mut lib = LibraryManager::open_in_memory(LibraryConfig::default()).unwrap();
    let source = lib
        .import_stream(
            "https://example.com/track.mp3",
            &TrackMetadata::default(),
            Some(StreamProvider::Http),
        )
        .unwrap();
    let err = lib
        .analyze_track(source.id(), AnalyzeTrackOptions::default())
        .unwrap_err();
    assert!(matches!(err, LibraryError::Unsupported(_)));
}

#[test]
fn remove_collection_entry_drops_orphaned_stream() {
    let mut lib = LibraryManager::open_in_memory(LibraryConfig::default()).unwrap();
    let meta = TrackMetadata {
        title: Some("Remote Track".into()),
        ..Default::default()
    };
    let source = lib
        .import_stream(
            "https://example.com/track.mp3",
            &meta,
            Some(StreamProvider::Http),
        )
        .unwrap();
    let pl = lib
        .add_collection(&NewCollection::playlist("Streaming", true))
        .unwrap();
    lib.add_collection_entry(&pl.id, source.id(), None).unwrap();

    let entry_id = lib.list_collection_entries(&pl.id).unwrap()[0].id.clone();
    lib.remove_collection_entry(&pl.id, &entry_id).unwrap();
    assert!(lib.get_track(source.id()).unwrap().is_none());
}

#[test]
fn remove_collection_entry_keeps_folder_linked_file() {
    let dir = tempfile::tempdir().unwrap();
    write_minimal_wav(&dir.path().join("keep.wav"));

    let (mut lib, folder) = library_with_synced_folder(dir.path());
    let track_id = lib.list_collection_tracks(&folder.id).unwrap()[0]
        .id()
        .clone();

    let pl = lib
        .add_collection(&NewCollection::playlist("Also", true))
        .unwrap();
    lib.add_collection_entry(&pl.id, &track_id, None).unwrap();
    let entry_id = lib.list_collection_entries(&pl.id).unwrap()[0].id.clone();
    lib.remove_collection_entry(&pl.id, &entry_id).unwrap();

    assert!(lib.get_track(&track_id).unwrap().is_some());
}

#[test]
fn import_stream_round_trip() {
    let mut lib = LibraryManager::open_in_memory(LibraryConfig::default()).unwrap();
    let meta = TrackMetadata {
        title: Some("Remote Track".into()),
        ..Default::default()
    };
    let source = lib
        .import_stream(
            "https://example.com/track.mp3",
            &meta,
            Some(StreamProvider::Http),
        )
        .unwrap();

    let AudioSource::Stream(stream) = &source else {
        panic!("expected stream source");
    };
    assert_eq!(stream.uri(), "https://example.com/track.mp3");
    assert_eq!(source.metadata().title.as_deref(), Some("Remote Track"));

    let pl = lib
        .add_collection(&NewCollection::playlist("Streaming", true))
        .unwrap();
    lib.add_collection_entry(&pl.id, source.id(), None).unwrap();
    assert_eq!(lib.list_collection_tracks(&pl.id).unwrap().len(), 1);
}

#[test]
fn open_persists_to_disk() {
    let dir = tempfile::tempdir().unwrap();
    let db = dir.path().join("lib.db");
    let music = dir.path().join("music");
    std::fs::create_dir_all(&music).unwrap();
    write_minimal_wav(&music.join("p.wav"));

    {
        let mut lib = LibraryManager::open(&db, LibraryConfig::default()).unwrap();
        let folder = lib.add_collection(&NewCollection::folder(&music)).unwrap();
        lib.sync_collection(Some(&folder.id)).unwrap();
        let pl = lib
            .add_collection(&NewCollection::playlist("All", true))
            .unwrap();
        let tracks = lib.list_collection_tracks(&folder.id).unwrap();
        lib.add_collection_entry(&pl.id, tracks[0].id(), None)
            .unwrap();
    }

    let lib = LibraryManager::open(&db, LibraryConfig::default()).unwrap();
    assert_eq!(lib.list_collections().unwrap().len(), 2);
    let folder = lib
        .list_collections()
        .unwrap()
        .into_iter()
        .find(|c| c.collection_type() == CollectionType::Folder)
        .unwrap();
    assert_eq!(lib.list_collection_tracks(&folder.id).unwrap().len(), 1);
}

// --- Optional DJ tag write-back (#451) -------------------------------------

/// 6 s of 120 BPM clicks — the fixture the engine tests use when they need a
/// detectable tempo. Copied into a temp dir: write-back must never touch a repo file.
#[cfg(feature = "analysis")]
fn short_beats_fixture_copy(dir: &Path) -> PathBuf {
    let source =
        Path::new(env!("CARGO_MANIFEST_DIR")).join("../../samples/fixtures/short-beats.wav");
    let path = dir.join("short-beats.wav");
    std::fs::copy(source, &path).unwrap();
    path
}

#[cfg(feature = "analysis")]
fn tagged_short_beats_fixture(dir: &Path, bpm: f64, key: Option<&str>) -> PathBuf {
    let wav = short_beats_fixture_copy(dir);
    codec::write_track_tags(
        &wav,
        &codec::TrackTags {
            bpm: Some(bpm),
            key: key.map(str::to_string),
            ..Default::default()
        },
    )
    .unwrap();
    wav
}

#[test]
fn file_upsert_preserves_canonical_grid_bpm_over_tag_bpm() {
    let dir = tempfile::tempdir().unwrap();
    let wav = dir.path().join("grid-bpm.wav");
    write_minimal_wav(&wav);

    let lib = LibraryManager::open_in_memory(LibraryConfig::default()).unwrap();
    let id = lib.import_file_path(&wav).unwrap().id().clone();
    lib.save_track_beat_grid(&id, 128.0, 0.0, false).unwrap();

    let mut metadata = lib.get_track(&id).unwrap().unwrap().metadata().clone();
    metadata.bpm = Some(90.0);
    lib.upsert_file_source(&wav, &metadata).unwrap();

    let stored = lib.get_track(&id).unwrap().unwrap().metadata().bpm;
    assert_eq!(stored, Some(128.0));
}

#[test]
fn file_upsert_without_grid_keeps_tag_bpm() {
    let dir = tempfile::tempdir().unwrap();
    let wav = dir.path().join("tag-bpm.wav");
    write_minimal_wav(&wav);

    let lib = LibraryManager::open_in_memory(LibraryConfig::default()).unwrap();
    let id = lib.import_file_path(&wav).unwrap().id().clone();

    let mut metadata = lib.get_track(&id).unwrap().unwrap().metadata().clone();
    metadata.bpm = Some(90.0);
    lib.upsert_file_source(&wav, &metadata).unwrap();

    let stored = lib.get_track(&id).unwrap().unwrap().metadata().bpm;
    assert_eq!(stored, Some(90.0));
}

#[test]
#[cfg(feature = "analysis")]
fn analysis_writes_a_canonical_grid_at_the_tagged_bpm() {
    let dir = tempfile::tempdir().unwrap();
    let wav = tagged_short_beats_fixture(dir.path(), 80.0, None);

    let mut lib = LibraryManager::open_in_memory(LibraryConfig::default()).unwrap();
    let id = lib.import_file_path(&wav).unwrap().id().clone();
    lib.analyze_track(&id, AnalyzeTrackOptions::default())
        .unwrap();

    let grid = crate::beat_grid::get_track_beat_grid(&lib.db, &id)
        .unwrap()
        .unwrap();
    assert_eq!(grid.source, crate::beat_grid::SOURCE_ANALYSIS);
    assert!((grid.bpm().unwrap() - 80.0).abs() < 0.01);
    let metadata = lib.get_track(&id).unwrap().unwrap().metadata().clone();
    assert!((metadata.bpm.unwrap() - 80.0).abs() < 0.01);
    assert_eq!(
        stored_track_row(&lib, &id).bpm_source.as_deref(),
        Some("tag")
    );
}

#[test]
#[cfg(feature = "analysis")]
fn analysis_without_force_keeps_tagged_bpm_and_key_with_write_back_enabled() {
    let dir = tempfile::tempdir().unwrap();
    let wav = tagged_short_beats_fixture(dir.path(), 87.0, Some("Cm"));

    let mut lib = LibraryManager::open_in_memory(LibraryConfig {
        tag_write_back: TagWriteBack::On,
    })
    .unwrap();
    let id = lib.import_file_path(&wav).unwrap().id().clone();
    let original_grid = lib.save_track_beat_grid(&id, 87.0, 0.25, false).unwrap();
    assert_eq!(
        stored_track_row(&lib, &id).bpm_source.as_deref(),
        Some(crate::SOURCE_MANUAL)
    );
    lib.analyze_track(&id, AnalyzeTrackOptions::default())
        .unwrap();

    let metadata = lib.get_track(&id).unwrap().unwrap().metadata().clone();
    assert_eq!(metadata.bpm, Some(87.0));
    assert_eq!(metadata.key.as_deref(), Some("Cm"));
    assert_eq!(lib.get_track_beat_grid(&id).unwrap(), Some(original_grid));
    assert_track_ownership(
        &lib,
        &id,
        Some(87.0),
        crate::SOURCE_MANUAL,
        Some("Cm"),
        Some("tag"),
    );
    let tags = crate::tags::read_tags(&wav).unwrap();
    assert_eq!(tags.bpm, Some(87.0));
    assert_eq!(tags.key.as_deref(), Some("Cm"));

    let forced = detector_fixture(&wav, 117.0, "F#m", true);
    lib.persist_file_analysis(&wav, &forced, false).unwrap();
    let replacement = stored_grid(&lib, &id);
    assert_eq!(replacement.source, crate::SOURCE_ANALYSIS);
    assert_eq!(replacement.bpm(), Some(117.0));
    assert_track_ownership(
        &lib,
        &id,
        Some(117.0),
        crate::SOURCE_ANALYSIS,
        Some("F#m"),
        Some(crate::SOURCE_ANALYSIS),
    );
}

#[cfg(feature = "analysis")]
pub(crate) fn detector_fixture(
    path: &Path,
    bpm: f64,
    key: &str,
    force: bool,
) -> ComputedFileAnalysis {
    use analyzer::{
        AnalysisConfig, AnalysisRunMetadata, BeatGridAnalysis, BpmAnalysis, KeyAnalysis,
    };

    let (tag_metadata, embedded_metadata) = crate::tags::read_file_metadata(path).unwrap();
    let period = 60.0 / bpm;
    let beats: Vec<f32> = (0..32)
        .map(|i| (0.02 + f64::from(i) * period) as f32)
        .collect();
    let downbeats: Vec<f32> = beats.iter().copied().step_by(4).collect();
    let analysis = analyzer::TrackAnalysis {
        bpm: Some(BpmAnalysis {
            bpm,
            confidence: 0.99,
        }),
        key: Some(KeyAnalysis {
            musical: key.into(),
            confidence: 0.99,
            clarity: 0.9,
        }),
        beat_grid: Some(BeatGridAnalysis {
            beats,
            bars: downbeats.clone(),
            downbeats,
            grid_stability: 0.99,
            beats_per_bar: 4,
        }),
        loudness_lufs: Some(-12.0),
        metadata: AnalysisRunMetadata {
            backend: "test".into(),
            backend_version: "1".into(),
            analyzed_at: "2026-01-01T00:00:00Z".into(),
            sample_rate: 8_000,
            duration_analyzed_ms: 1_000,
        },
        cue_ms: Some(20),
    };
    let config = AnalysisConfig::default();
    let canonical_loudness_lufs = preferred_loudness_lufs(
        analysis.loudness_lufs,
        tag_metadata.replaygain_track_gain_db,
    );
    ComputedFileAnalysis {
        tag_metadata,
        embedded_metadata,
        analysis,
        force,
        min_bpm_confidence: config.min_bpm_confidence,
        min_key_confidence: config.min_key_confidence,
        canonical_loudness_lufs,
    }
}

fn stored_track_row(lib: &LibraryManager, id: &TrackId) -> crate::entity::tracks::Model {
    use sea_orm::EntityTrait;
    crate::entity::TrackEntity::find_by_id(id.as_str())
        .one(lib.db.conn().unwrap().as_connection())
        .unwrap()
        .unwrap()
}

#[cfg(feature = "analysis")]
fn assert_track_ownership(
    lib: &LibraryManager,
    id: &TrackId,
    bpm: Option<f64>,
    bpm_source: &str,
    key: Option<&str>,
    key_source: Option<&str>,
) {
    let row = stored_track_row(lib, id);
    assert_eq!(
        (
            row.bpm,
            row.bpm_source.as_deref(),
            row.key.as_deref(),
            row.key_source.as_deref()
        ),
        (bpm, Some(bpm_source), key, key_source),
    );
}

#[cfg(feature = "analysis")]
fn audit_rows(lib: &LibraryManager, id: &TrackId) -> Vec<crate::entity::track_analysis::Model> {
    use crate::entity::{track_analysis::Column, TrackAnalysisEntity};
    use sea_orm::{ColumnTrait, EntityTrait, QueryFilter, QueryOrder};
    TrackAnalysisEntity::find()
        .filter(Column::TrackId.eq(id.as_str()))
        .order_by_asc(Column::Id)
        .all(lib.db.conn().unwrap().as_connection())
        .unwrap()
}

#[test]
#[cfg(feature = "analysis")]
fn analysis_persists_tag_aligned_metrical_families_without_changing_the_audit() {
    for bpm in [117.0, 156.0, 39.0, 104.0, 234.0] {
        let dir = tempfile::tempdir().unwrap();
        let wav = tagged_short_beats_fixture(dir.path(), 78.0, Some("Am"));
        let lib = LibraryManager::open_in_memory(LibraryConfig::default()).unwrap();
        let first = detector_fixture(&wav, bpm, "F#m", false);
        let (source, _) = lib.persist_file_analysis(&wav, &first, false).unwrap();
        let id = source.id();
        assert_track_ownership(&lib, id, Some(78.0), "tag", Some("Am"), Some("tag"));
        let grid = stored_grid(&lib, id);
        assert_eq!(grid.source, crate::SOURCE_ANALYSIS);
        assert_eq!(grid.segments.len(), 1, "detector BPM {bpm}");
        assert_eq!(grid.segments[0].bpm, 78.0);

        let rows = audit_rows(&lib, id);
        assert_eq!(rows.len(), 1);
        let raw = &rows[0];
        assert_eq!(raw.bpm, Some(bpm));
        assert_eq!(raw.key.as_deref(), Some("F#m"));
        assert_eq!(raw.loudness_lufs, Some(-12.0));
        let raw_grid: analyzer::BeatGridAnalysis =
            serde_json::from_str(raw.beat_grid_json.as_deref().unwrap()).unwrap();
        assert_eq!(Some(&raw_grid), first.analysis.beat_grid.as_ref());
        let period = f64::from(raw_grid.beats[1] - raw_grid.beats[0]);
        assert!((period - 60.0 / bpm).abs() < 1e-6, "raw period {period}");

        let second = detector_fixture(&wav, 90.0, "Dm", false);
        lib.persist_file_analysis(&wav, &second, false).unwrap();
        let rows = audit_rows(&lib, id);
        assert_eq!(rows.len(), 2);
        assert_eq!(
            &rows[0], raw,
            "a new run must not mutate an earlier audit row"
        );
        assert_ne!(rows[0].id, rows[1].id);
        assert_eq!(rows[0].analyzed_at, rows[1].analyzed_at);
        assert_eq!(rows[1].bpm, Some(90.0));
        assert_eq!(rows[1].key.as_deref(), Some("Dm"));
        assert_eq!(rows[1].loudness_lufs, Some(-12.0));
        assert_track_ownership(&lib, id, Some(78.0), "tag", Some("Am"), Some("tag"));
        assert_eq!(stored_grid(&lib, id), grid);
        assert_eq!(lib.track_loudness_lufs(id).unwrap(), Some(-12.0));
    }
}

#[test]
#[cfg(feature = "analysis")]
fn replaygain_affects_canonical_loudness_not_the_detector_audit() {
    let dir = tempfile::tempdir().unwrap();
    let wav = dir.path().join("replaygain.wav");
    write_tagged_wav(
        &wav,
        &id3_tag(&[id3_frame(b"TXXX", b"\0REPLAYGAIN_TRACK_GAIN\0+3.20 dB")]),
    );
    let lib = LibraryManager::open_in_memory(LibraryConfig::default()).unwrap();
    let computed = detector_fixture(&wav, 117.0, "F#m", false);
    assert_eq!(computed.tag_metadata.replaygain_track_gain_db, Some(3.2));
    let (source, _) = lib.persist_file_analysis(&wav, &computed, false).unwrap();
    assert_eq!(
        stored_track_row(&lib, source.id()).loudness_lufs,
        Some(-21.2)
    );
    assert_eq!(lib.track_loudness_lufs(source.id()).unwrap(), Some(-21.2));
    assert_eq!(audit_rows(&lib, source.id())[0].loudness_lufs, Some(-12.0));
}

#[test]
#[cfg(feature = "analysis")]
fn manual_metadata_edits_retime_or_clear_a_single_segment_grid() {
    let dir = tempfile::tempdir().unwrap();
    let wav = tagged_short_beats_fixture(dir.path(), 78.0, Some("Am"));
    let lib = LibraryManager::open_in_memory(LibraryConfig::default()).unwrap();
    let computed = detector_fixture(&wav, 117.0, "F#m", false);
    let (source, _) = lib.persist_file_analysis(&wav, &computed, false).unwrap();
    let id = source.id();
    let before = stored_grid(&lib, id);
    assert_eq!(before.segments.len(), 1);

    let mut edit = TrackMetadataEdit {
        title: Some("New title".into()),
        bpm: Some(78.0),
        key: Some("Am".into()),
        ..TrackMetadataEdit::default()
    };
    lib.update_track_metadata(id, edit.clone()).unwrap();
    assert_eq!(
        stored_track_row(&lib, id).title.as_deref(),
        Some("New title")
    );
    assert_track_ownership(&lib, id, Some(78.0), "tag", Some("Am"), Some("tag"));
    assert_eq!(stored_grid(&lib, id), before);

    edit.bpm = Some(80.0);
    edit.key = Some("Em".into());
    lib.update_track_metadata(id, edit.clone()).unwrap();
    let edited = stored_grid(&lib, id);
    assert_eq!(edited.segments.len(), 1);
    assert_eq!(edited.segments[0].bpm, 80.0);
    assert_eq!(edited.first_beat_ms(), before.first_beat_ms());
    lib.persist_file_analysis(&wav, &computed, false).unwrap();
    assert_track_ownership(
        &lib,
        id,
        Some(80.0),
        crate::SOURCE_MANUAL,
        Some("Em"),
        Some(crate::SOURCE_MANUAL),
    );
    assert_eq!(stored_grid(&lib, id), edited);

    edit.bpm = None;
    edit.key = None;
    lib.update_track_metadata(id, edit).unwrap();
    assert_track_ownership(
        &lib,
        id,
        None,
        crate::SOURCE_MANUAL,
        None,
        Some(crate::SOURCE_MANUAL),
    );
    assert!(lib.get_track_beat_grid(id).unwrap().is_none());
    lib.persist_file_analysis(&wav, &computed, false).unwrap();
    assert_track_ownership(
        &lib,
        id,
        None,
        crate::SOURCE_MANUAL,
        None,
        Some(crate::SOURCE_MANUAL),
    );
    assert!(lib.get_track_beat_grid(id).unwrap().is_none());
}

#[test]
#[cfg(feature = "analysis")]
fn adapter_import_facts_survive_discovery_and_yield_to_forced_analysis() {
    let dir = tempfile::tempdir().unwrap();
    let wav = tagged_short_beats_fixture(dir.path(), 95.0, Some("Em"));
    let mut lib = LibraryManager::open_in_memory(LibraryConfig::default()).unwrap();
    let imported = WritableLibrary::import_track(
        &mut lib,
        &wav,
        &TrackMetadata {
            bpm: Some(92.0),
            key: Some("Dm".into()),
            ..TrackMetadata::default()
        },
    )
    .unwrap();
    let id = imported.source.id();
    assert_track_ownership(
        &lib,
        id,
        Some(92.0),
        crate::SOURCE_IMPORT,
        Some("Dm"),
        Some(crate::SOURCE_IMPORT),
    );
    assert!(lib.get_track_beat_grid(id).unwrap().is_none());

    lib.refresh_file_source(&wav).unwrap();
    assert_track_ownership(
        &lib,
        id,
        Some(92.0),
        crate::SOURCE_IMPORT,
        Some("Dm"),
        Some(crate::SOURCE_IMPORT),
    );
    let mut computed = detector_fixture(&wav, 117.0, "F#m", false);
    assert_eq!(computed.tag_metadata.bpm, Some(95.0));
    assert_eq!(computed.tag_metadata.key.as_deref(), Some("Em"));
    // Isolate ownership of the track fields from ownership of a grid.
    computed.analysis.beat_grid = None;
    lib.persist_file_analysis(&wav, &computed, false).unwrap();
    assert_track_ownership(
        &lib,
        id,
        Some(92.0),
        crate::SOURCE_IMPORT,
        Some("Dm"),
        Some(crate::SOURCE_IMPORT),
    );
    assert!(lib.get_track_beat_grid(id).unwrap().is_none());

    computed.force = true;
    lib.persist_file_analysis(&wav, &computed, false).unwrap();
    assert_track_ownership(
        &lib,
        id,
        Some(117.0),
        crate::SOURCE_ANALYSIS,
        Some("F#m"),
        Some(crate::SOURCE_ANALYSIS),
    );
}

#[test]
#[cfg(feature = "analysis")]
fn analyze_track_writes_dj_tags_back_when_enabled() {
    let dir = tempfile::tempdir().unwrap();
    let wav = short_beats_fixture_copy(dir.path());

    let mut lib = LibraryManager::open_in_memory(LibraryConfig {
        tag_write_back: TagWriteBack::On,
    })
    .unwrap();
    let id = lib.import_file_path(&wav).unwrap().id().clone();
    lib.analyze_track(&id, AnalyzeTrackOptions::force())
        .unwrap();

    let metadata = lib.get_track(&id).unwrap().unwrap().metadata().clone();
    let bpm = metadata.bpm.expect("analysis should produce a BPM");
    let tags = crate::tags::read_tags(&wav).unwrap();
    // The file tag mirrors the library value; ID3v2 TBPM is integer-only.
    assert_eq!(tags.bpm, Some(bpm.round()));
    assert_eq!(tags.key, metadata.key);

    // Re-running analysis with the same result must not rewrite the file.
    let before = std::fs::read(&wav).unwrap();
    lib.analyze_track(&id, AnalyzeTrackOptions::force())
        .unwrap();
    assert_eq!(std::fs::read(&wav).unwrap(), before);
}

#[test]
#[cfg(feature = "analysis")]
fn analyze_track_leaves_files_untouched_when_write_back_is_off() {
    let dir = tempfile::tempdir().unwrap();
    let wav = short_beats_fixture_copy(dir.path());
    let before = std::fs::read(&wav).unwrap();

    let mut lib = LibraryManager::open_in_memory(LibraryConfig::default()).unwrap();
    assert!(!lib.config().tag_write_back.is_on());
    let id = lib.import_file_path(&wav).unwrap().id().clone();
    lib.analyze_track(&id, AnalyzeTrackOptions::force())
        .unwrap();

    assert!(lib
        .get_track(&id)
        .unwrap()
        .unwrap()
        .metadata()
        .bpm
        .is_some());
    assert_eq!(std::fs::read(&wav).unwrap(), before);
    assert!(crate::tags::read_tags(&wav).unwrap().bpm.is_none());
}

#[test]
fn app_managed_tags_round_trip_through_write_back() {
    let dir = tempfile::tempdir().unwrap();
    let wav = dir.path().join("detail.wav");
    write_analysis_wav(&wav);

    let lib = LibraryManager::open_in_memory(LibraryConfig {
        tag_write_back: TagWriteBack::On,
    })
    .unwrap();
    let id = lib.import_file_path(&wav).unwrap().id().clone();
    seed_all_detail_fields(&lib, &id, 4, "Peak time", 2024, 3);

    let metadata = lib.get_track(&id).unwrap().unwrap().metadata().clone();
    let tags = crate::tags::app_managed_tags(&metadata);
    assert!(crate::tags::write_back_track_tags(&wav, &tags).is_some());

    let read = crate::tags::read_tags(&wav).unwrap();
    assert_eq!(read.comment.as_deref(), Some("Peak time"));
    assert_eq!(read.year, Some(2024));
    assert_eq!(read.track_number, Some(3));
    assert_eq!(read.disc_number, Some(2));
    assert_eq!(read.color_label, Some(library_core::ColorLabel::Aqua));
    // The rating mirrors into ID3v2 `POPM` frames and reads back.
    assert_eq!(read.rating, Some(4));
    assert_eq!(metadata.rating, Some(4));
}

#[test]
fn save_beat_grid_cmd_writes_bpm_back_when_enabled() {
    use bus_api::Event;
    use bus_api::SaveBeatGrid;
    use std::time::{Duration, Instant};

    let dir = tempfile::tempdir().unwrap();
    let wav = dir.path().join("grid.wav");
    write_analysis_wav(&wav);

    let session = LibrarySession::open_in_memory(LibraryConfig {
        tag_write_back: TagWriteBack::On,
    })
    .unwrap();
    let track_id = {
        let library = session.library();
        let lib = library.lock().unwrap();
        lib.import_file_path(&wav).unwrap().id().clone()
    };

    let mut rx = session.subscribe_evt("test").unwrap();
    session
        .publish_cmd(Command::SaveBeatGrid(SaveBeatGrid {
            track_id: track_id.as_str().to_string(),
            bpm: 124.0,
            first_beat_secs: 0.25,
            replace: false,
        }))
        .unwrap();

    let deadline = Instant::now() + Duration::from_secs(5);
    let mut seen = false;
    while Instant::now() < deadline && !seen {
        match rx.recv_timeout(Duration::from_millis(50)) {
            Ok(Some(event)) => {
                // The subscription is unfiltered, so match the track explicitly.
                if let Event::BeatGridChanged(changed) = event.as_ref() {
                    if changed.track_id == track_id.as_str() {
                        seen = true;
                    }
                }
            }
            Ok(None) => continue,
            Err(_) => break,
        }
    }
    assert!(seen, "beat grid change should be published");

    let tags = crate::tags::read_tags(&wav).unwrap();
    assert_eq!(tags.bpm, Some(124.0));
}

#[test]
#[cfg(feature = "analysis")]
fn persist_file_analysis_defers_tag_write_back_to_its_caller() {
    use crate::analysis::compute_file_analysis;

    let dir = tempfile::tempdir().unwrap();
    let wav = short_beats_fixture_copy(dir.path());

    let lib = LibraryManager::open_in_memory(LibraryConfig {
        tag_write_back: TagWriteBack::On,
    })
    .unwrap();
    lib.import_file_path(&wav).unwrap();
    let computed = compute_file_analysis(&wav, AnalyzeTrackOptions::force()).unwrap();
    assert_eq!(
        computed.tag_metadata.bpm, None,
        "fixture has no ordinary BPM"
    );
    let (source, plan) = lib.persist_file_analysis(&wav, &computed, false).unwrap();
    let bpm = source
        .metadata()
        .bpm
        .expect("analysis should persist a BPM");

    // Planning happens under the lock; the file must not be touched yet, because
    // callers hold the manager mutex while they call this.
    assert!(crate::tags::read_tags(&wav).unwrap().bpm.is_none());

    // Executing the plan (callers do this after dropping the lock) writes it.
    let plan = plan.expect("write-back on should produce a plan");
    assert!(plan.execute_with_library(&lib).is_some());
    assert_eq!(
        crate::tags::read_tags(&wav).unwrap().bpm,
        Some(bpm.round()),
        "planned value should reach the file"
    );

    // With the setting off there is nothing to run later.
    let off = LibraryManager::open_in_memory(LibraryConfig::default()).unwrap();
    off.import_file_path(&wav).unwrap();
    let (_, plan) = off.persist_file_analysis(&wav, &computed, false).unwrap();
    assert!(plan.is_none());
}

fn seed_all_detail_fields(
    lib: &LibraryManager,
    id: &library_core::TrackId,
    rating: u8,
    comment: &str,
    year: u16,
    track_number: u16,
) {
    lib.update_track_metadata(
        id,
        TrackMetadataEdit {
            rating: Some(rating),
            comment: Some(comment.into()),
            year: Some(year),
            track_number: Some(track_number),
            disc_number: Some(2),
            color_label: Some(library_core::ColorLabel::Aqua),
            ..TrackMetadataEdit::default()
        },
    )
    .unwrap();
}

#[cfg(feature = "analysis")]
struct ReanalysisFixture {
    _dir: tempfile::TempDir,
    wav: std::path::PathBuf,
    lib: LibraryManager,
    id: library_core::TrackId,
}

#[cfg(feature = "analysis")]
fn reanalysis_fixture() -> ReanalysisFixture {
    let dir = tempfile::tempdir().unwrap();
    let wav = short_beats_fixture_copy(dir.path());
    let lib = LibraryManager::open_in_memory(LibraryConfig::default()).unwrap();
    let id = lib.import_file_path(&wav).unwrap().id().clone();
    ReanalysisFixture {
        _dir: dir,
        wav,
        lib,
        id,
    }
}

#[test]
#[cfg(feature = "analysis")]
fn clearing_user_metadata_survives_reanalysis() {
    use crate::analysis::compute_file_analysis;

    let fixture = reanalysis_fixture();
    let wav = &fixture.wav;
    let lib = &fixture.lib;
    let id = &fixture.id;

    // Stale tags on disk would resurrect every field without the editor marker.
    let tags = codec::TrackTags {
        comment: Some("Keep me".into()),
        year: Some(1999),
        track_number: Some(7),
        disc_number: Some(2),
        color: Some("Aqua".into()),
        ..codec::TrackTags::default()
    };
    assert!(crate::tags::write_back_track_tags(wav, &tags).is_some());

    lib.update_track_metadata(id, TrackMetadataEdit::default())
        .unwrap();

    let computed = compute_file_analysis(wav, AnalyzeTrackOptions::force()).unwrap();
    assert_eq!(
        computed.tag_metadata.comment.as_deref(),
        Some("Keep me"),
        "file still carries the stale tag"
    );
    let (source, _) = lib.persist_file_analysis(wav, &computed, false).unwrap();
    let stored = source.metadata();
    assert_eq!(stored.comment, None);
    assert_eq!(stored.year, None);
    assert_eq!(stored.track_number, None);
    assert_eq!(stored.disc_number, None);
    assert_eq!(stored.color_label, None);
}

#[test]
#[cfg(feature = "analysis")]
fn folder_resync_preserves_edited_metadata() {
    let dir = tempfile::tempdir().unwrap();
    short_beats_fixture_copy(dir.path());
    let (mut lib, folder) = library_with_synced_folder(dir.path());
    let id = lib.list_collection_tracks(&folder.id).unwrap()[0]
        .id()
        .clone();

    seed_all_detail_fields(&lib, &id, 5, "Keep me", 1999, 7);
    lib.sync_collection(Some(&folder.id)).unwrap();

    let stored = lib.get_track(&id).unwrap().unwrap().metadata().clone();
    assert_eq!(stored.rating, Some(5));
    assert_eq!(stored.comment.as_deref(), Some("Keep me"));
    assert_eq!(stored.year, Some(1999));
    assert_eq!(stored.track_number, Some(7));
    assert_eq!(stored.disc_number, Some(2));
    assert_eq!(stored.color_label, Some(library_core::ColorLabel::Aqua));
}

#[test]
#[cfg(feature = "analysis")]
fn reanalysis_preserves_user_metadata_missing_from_file_tags() {
    let fixture = reanalysis_fixture();
    let wav = &fixture.wav;
    let lib = &fixture.lib;
    let id = &fixture.id;
    seed_all_detail_fields(lib, id, 5, "Keep me", 1999, 7);

    let computed = compute_file_analysis(wav, AnalyzeTrackOptions::force()).unwrap();
    assert_eq!(
        computed.tag_metadata.rating, None,
        "fixture carries no rating tag"
    );
    let (source, _) = lib.persist_file_analysis(wav, &computed, false).unwrap();

    let stored = source.metadata();
    assert_eq!(stored.rating, Some(5));
    assert_eq!(stored.comment.as_deref(), Some("Keep me"));
    assert_eq!(stored.year, Some(1999));
    assert_eq!(stored.track_number, Some(7));
    assert_eq!(stored.disc_number, Some(2));
    assert_eq!(stored.color_label, Some(library_core::ColorLabel::Aqua));
}

#[test]
#[cfg(feature = "analysis")]
fn refresh_preserves_edited_metadata() {
    let fixture = reanalysis_fixture();
    seed_all_detail_fields(&fixture.lib, &fixture.id, 5, "Keep me", 1999, 7);

    fixture.lib.refresh_file_source(&fixture.wav).unwrap();

    let stored = fixture
        .lib
        .get_track(&fixture.id)
        .unwrap()
        .unwrap()
        .metadata()
        .clone();
    assert_eq!(stored.rating, Some(5));
    assert_eq!(stored.comment.as_deref(), Some("Keep me"));
    assert_eq!(stored.year, Some(1999));
    assert_eq!(stored.track_number, Some(7));
    assert_eq!(stored.disc_number, Some(2));
    assert_eq!(stored.color_label, Some(library_core::ColorLabel::Aqua));
}

/// A library holding one already-analyzed `silence + tone` track.
#[cfg(feature = "analysis")]
struct CueFixture {
    _dir: tempfile::TempDir,
    lib: LibraryManager,
    wav: PathBuf,
    id: TrackId,
}

#[cfg(feature = "analysis")]
fn cue_fixture(silence_ms: u32) -> CueFixture {
    let dir = tempfile::tempdir().unwrap();
    let wav = dir.path().join("cue.wav");
    write_silence_then_tone_wav(&wav, silence_ms, 500, 48_000);
    let lib = LibraryManager::open_in_memory(LibraryConfig::default()).unwrap();
    let id = lib.import_file_path(&wav).unwrap().id().clone();
    let computed = compute_file_analysis(&wav, AnalyzeTrackOptions::force()).unwrap();
    lib.persist_file_analysis(&wav, &computed, false).unwrap();
    CueFixture {
        _dir: dir,
        lib,
        wav,
        id,
    }
}

#[cfg(feature = "analysis")]
fn delete_cue_row(lib: &LibraryManager, id: &TrackId) {
    use sea_orm::EntityTrait;
    crate::entity::TrackCueEntity::delete_by_id(id.as_str())
        .exec(lib.db.conn().unwrap().as_connection())
        .unwrap();
}

#[test]
#[cfg(feature = "analysis")]
fn analysis_fills_the_track_cue_when_absent() {
    let fixture = cue_fixture(1000);

    assert_eq!(
        fixture.lib.track_cue(&fixture.id).unwrap(),
        Some(TrackCue {
            position_ms: 1000,
            source: CueSource::Analysis,
        })
    );
}

#[test]
#[cfg(feature = "analysis")]
fn analysis_refreshes_its_own_cue() {
    let fixture = cue_fixture(1000);
    assert_eq!(
        fixture
            .lib
            .track_cue(&fixture.id)
            .unwrap()
            .unwrap()
            .position_ms,
        1000
    );

    // A second analysis run (e.g. after a threshold change) owns its row.
    let mut computed = compute_file_analysis(&fixture.wav, AnalyzeTrackOptions::force()).unwrap();
    computed.analysis.cue_ms = Some(750);
    fixture
        .lib
        .persist_file_analysis(&fixture.wav, &computed, false)
        .unwrap();

    assert_eq!(
        fixture.lib.track_cue(&fixture.id).unwrap(),
        Some(TrackCue {
            position_ms: 750,
            source: CueSource::Analysis,
        })
    );
}

#[test]
#[cfg(feature = "analysis")]
fn analysis_does_not_overwrite_a_manual_cue() {
    let fixture = cue_fixture(1000);
    fixture.lib.save_track_cue(&fixture.id, 250).unwrap();

    let mut computed = compute_file_analysis(&fixture.wav, AnalyzeTrackOptions::force()).unwrap();
    computed.analysis.cue_ms = Some(1000);
    fixture
        .lib
        .persist_file_analysis(&fixture.wav, &computed, false)
        .unwrap();

    assert_eq!(
        fixture.lib.track_cue(&fixture.id).unwrap(),
        Some(TrackCue {
            position_ms: 250,
            source: CueSource::Manual,
        })
    );
}

#[test]
#[cfg(feature = "analysis")]
fn import_fills_only_without_a_cue() {
    let mut fixture = cue_fixture(1000);
    fixture.lib.save_track_cue(&fixture.id, 250).unwrap();
    WritableLibrary::import_track_cue(&mut fixture.lib, &fixture.id, 900).unwrap();
    assert_eq!(
        fixture.lib.track_cue(&fixture.id).unwrap(),
        Some(TrackCue {
            position_ms: 250,
            source: CueSource::Manual,
        }),
        "an import never beats a manual cue"
    );

    delete_cue_row(&fixture.lib, &fixture.id);
    assert_eq!(fixture.lib.track_cue(&fixture.id).unwrap(), None);
    WritableLibrary::import_track_cue(&mut fixture.lib, &fixture.id, 900).unwrap();
    assert_eq!(
        fixture.lib.track_cue(&fixture.id).unwrap(),
        Some(TrackCue {
            position_ms: 900,
            source: CueSource::Import,
        })
    );
}

#[test]
#[cfg(feature = "analysis")]
fn needs_playback_analysis_waits_for_the_cue() {
    let fixture = cue_fixture(1000);
    assert!(
        !fixture.lib.needs_playback_analysis(&fixture.id).unwrap(),
        "a loud, cued track needs no further analysis"
    );

    delete_cue_row(&fixture.lib, &fixture.id);
    assert!(
        fixture.lib.needs_playback_analysis(&fixture.id).unwrap(),
        "a track with no cue row must be analyzed again"
    );
}

// ---------------------------------------------------------------------------
// Serato / Mixed In Key embedded metadata (#742)
// ---------------------------------------------------------------------------

pub(crate) fn serato_fixture(relative: &str) -> Vec<u8> {
    let path = Path::new(env!("CARGO_MANIFEST_DIR"))
        .join("../codec/src/serato/fixtures")
        .join(relative);
    std::fs::read(&path).unwrap_or_else(|err| panic!("fixture {}: {err}", path.display()))
}

fn syncsafe_bytes(len: usize) -> [u8; 4] {
    [
        ((len >> 21) & 0x7F) as u8,
        ((len >> 14) & 0x7F) as u8,
        ((len >> 7) & 0x7F) as u8,
        (len & 0x7F) as u8,
    ]
}

fn id3_frame(id: &[u8; 4], data: &[u8]) -> Vec<u8> {
    let mut out = Vec::new();
    out.extend_from_slice(id);
    out.extend_from_slice(&syncsafe_bytes(data.len()));
    out.extend_from_slice(&[0, 0]);
    out.extend_from_slice(data);
    out
}

pub(crate) fn geob_frame(description: &str, object: &[u8]) -> Vec<u8> {
    let mut data = vec![0u8];
    data.extend_from_slice(b"application/octet-stream");
    data.push(0);
    data.push(0);
    data.extend_from_slice(description.as_bytes());
    data.push(0);
    data.extend_from_slice(object);
    id3_frame(b"GEOB", &data)
}

pub(crate) fn id3_tag(frames: &[Vec<u8>]) -> Vec<u8> {
    let body: Vec<u8> = frames.concat();
    let mut out = Vec::new();
    out.extend_from_slice(b"ID3");
    out.extend_from_slice(&[4, 0, 0]);
    out.extend_from_slice(&syncsafe_bytes(body.len()));
    out.extend_from_slice(&body);
    out
}

pub(crate) fn mik_key_body(key: &str) -> Vec<u8> {
    use base64::Engine as _;
    let json = serde_json::json!({"key": key, "source": "mixedinkey", "algorithm": 94});
    base64::engine::general_purpose::STANDARD
        .encode(serde_json::to_vec(&json).unwrap())
        .into_bytes()
}

pub(crate) fn tea_leaves_tag() -> Vec<u8> {
    let tag = serato_fixture("tea-leaves.id3");
    assert_eq!(tag.len(), 1464);
    tag
}

fn push_chunk(out: &mut Vec<u8>, id: &[u8; 4], data: &[u8], big_endian: bool) {
    out.extend_from_slice(id);
    let len = data.len() as u32;
    let len_bytes = if big_endian {
        len.to_be_bytes()
    } else {
        len.to_le_bytes()
    };
    out.extend_from_slice(&len_bytes);
    out.extend_from_slice(data);
    if data.len() % 2 == 1 {
        out.push(0);
    }
}

/// 3 s mono 48 kHz sine, so both the analyzer and the decoder can run on it.
fn sine_pcm_48k(seconds: u32) -> Vec<u8> {
    let sample_rate = 48_000u32;
    let mut pcm = Vec::with_capacity((sample_rate * seconds * 2) as usize);
    for index in 0..sample_rate * seconds {
        let time = index as f32 / sample_rate as f32;
        let sample =
            (0.25 * (2.0 * std::f32::consts::PI * 440.0 * time).sin() * i16::MAX as f32) as i16;
        pcm.extend_from_slice(&sample.to_le_bytes());
    }
    pcm
}

pub(crate) fn write_tagged_wav(path: &Path, tag: &[u8]) {
    let sample_rate = 48_000u32;
    let pcm = sine_pcm_48k(3);
    let mut fmt = Vec::new();
    fmt.extend_from_slice(&1u16.to_le_bytes());
    fmt.extend_from_slice(&1u16.to_le_bytes());
    fmt.extend_from_slice(&sample_rate.to_le_bytes());
    fmt.extend_from_slice(&(sample_rate * 2).to_le_bytes());
    fmt.extend_from_slice(&2u16.to_le_bytes());
    fmt.extend_from_slice(&16u16.to_le_bytes());

    let mut chunks = Vec::new();
    push_chunk(&mut chunks, b"fmt ", &fmt, false);
    push_chunk(&mut chunks, b"data", &pcm, false);
    push_chunk(&mut chunks, b"id3 ", tag, false);

    let mut out = Vec::new();
    out.extend_from_slice(b"RIFF");
    out.extend_from_slice(&((chunks.len() + 4) as u32).to_le_bytes());
    out.extend_from_slice(b"WAVE");
    out.extend_from_slice(&chunks);
    std::fs::write(path, out).unwrap();
}

/// Minimal playable AIFF: 4410 mono 16-bit big-endian silent frames at 44.1 kHz.
fn write_tagged_aiff(path: &Path, tag: &[u8]) {
    let frames: u32 = 4_410;
    let mut comm = Vec::new();
    comm.extend_from_slice(&1u16.to_be_bytes()); // one channel
    comm.extend_from_slice(&frames.to_be_bytes());
    comm.extend_from_slice(&16u16.to_be_bytes());
    comm.extend_from_slice(&[0x40, 0x0E, 0xAC, 0x44, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00]);

    let mut ssnd = Vec::new();
    ssnd.extend_from_slice(&[0u8; 8]);
    ssnd.resize(8 + frames as usize * 2, 0);

    let mut chunks = Vec::new();
    push_chunk(&mut chunks, b"COMM", &comm, true);
    push_chunk(&mut chunks, b"SSND", &ssnd, true);
    push_chunk(&mut chunks, b"ID3 ", tag, true);

    let mut out = Vec::new();
    out.extend_from_slice(b"FORM");
    out.extend_from_slice(&((chunks.len() + 4) as u32).to_be_bytes());
    out.extend_from_slice(b"AIFF");
    out.extend_from_slice(&chunks);
    std::fs::write(path, out).unwrap();
}

fn write_tagged_mp3(path: &Path, tag: &[u8]) {
    let carrier = serato_fixture("carriers/empty.mp3");
    let mut out = tag.to_vec();
    out.extend_from_slice(&carrier);
    std::fs::write(path, out).unwrap();
}

/// Minimal standalone FLAC carrying raw Vorbis-comment values.
///
/// `fLaC`, a valid STREAMINFO block and one VORBIS_COMMENT block, with no audio
/// frames — the header-only shape the codec's own FLAC write tests use, so
/// lofty can read and rewrite it without a vendored audio stream.
pub(crate) fn write_flac_comments(path: &Path, comments: &[(&str, &[u8])]) {
    let mut streaminfo = Vec::new();
    streaminfo.extend_from_slice(&4_096u16.to_be_bytes()); // minimum block size
    streaminfo.extend_from_slice(&4_096u16.to_be_bytes()); // maximum block size
    streaminfo.extend_from_slice(&[0, 0, 0]); // minimum frame size unknown
    streaminfo.extend_from_slice(&[0, 0, 0]); // maximum frame size unknown
                                              // Sample rate 44.1 kHz, stereo, 16 bits per sample, zero samples.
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
        let vendor = b"mixar library test carrier";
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
        out.push(0x80 | 4); // VORBIS_COMMENT, last
        out.extend_from_slice(&(body.len() as u32).to_be_bytes()[1..]);
        out.extend_from_slice(&body);
    }
    std::fs::write(path, out).unwrap();
}

/// One MP4 atom: big-endian size, four-byte identifier, payload.
fn mp4_atom(id: &[u8; 4], data: &[u8]) -> Vec<u8> {
    let mut out = Vec::new();
    out.extend_from_slice(&(u32::try_from(8 + data.len()).unwrap()).to_be_bytes());
    out.extend_from_slice(id);
    out.extend_from_slice(data);
    out
}

/// A minimal silent audio track.
///
/// `lofty`'s `Probe::read` needs one `trak` with an `mdia` holding a sound
/// `hdlr` and an `mdhd`; properties are not read from it here, but the timescale
/// is nonzero so the track is a valid M4A (no audio samples are needed).
fn mp4_silent_trak() -> Vec<u8> {
    let mut mdhd = Vec::new();
    mdhd.extend_from_slice(&0u32.to_be_bytes()); // version + flags
    mdhd.extend_from_slice(&0u32.to_be_bytes()); // creation time
    mdhd.extend_from_slice(&0u32.to_be_bytes()); // modification time
    mdhd.extend_from_slice(&44_100u32.to_be_bytes()); // timescale
    mdhd.extend_from_slice(&0u32.to_be_bytes()); // duration
    mdhd.extend_from_slice(&0u16.to_be_bytes()); // language
    mdhd.extend_from_slice(&0u16.to_be_bytes()); // quality

    let mut hdlr = Vec::new();
    hdlr.extend_from_slice(&[0u8; 8]); // version + flags + pre_defined
    hdlr.extend_from_slice(b"soun"); // handler type
    hdlr.extend_from_slice(&[0u8; 12]); // reserved
    hdlr.push(0); // empty name

    let mut mdia = Vec::new();
    mdia.extend_from_slice(&mp4_atom(b"mdhd", &mdhd));
    mdia.extend_from_slice(&mp4_atom(b"hdlr", &hdlr));
    mp4_atom(b"trak", &mp4_atom(b"mdia", &mdia))
}

/// Minimal MP4/M4A carrying `com.serato.dj` freeform atoms.
///
/// `ftyp`, a zero-length silent track and `moov/udta/meta/ilst`, with each
/// value stored as UTF-8 data. The silent track is what `lofty`'s `Probe::read`
/// needs to parse the container; no audio samples are stored.
pub(crate) fn write_mp4_serato(path: &Path, values: &[(&str, &[u8])]) {
    let mut ftyp = Vec::new();
    ftyp.extend_from_slice(b"M4A ");
    ftyp.extend_from_slice(&0u32.to_be_bytes());
    ftyp.extend_from_slice(b"M4A ");
    ftyp.extend_from_slice(b"isom");
    ftyp.extend_from_slice(b"mp42");

    let mut ilst_body = Vec::new();
    for (name, value) in values {
        let mut data = Vec::new();
        data.extend_from_slice(&1u32.to_be_bytes()); // UTF-8
        data.extend_from_slice(&0u32.to_be_bytes()); // locale
        data.extend_from_slice(value);
        let mut freeform = Vec::new();
        freeform.extend_from_slice(&mp4_atom(
            b"mean",
            &[&[0u8; 4][..], codec::serato::SERATO_DJ_MEAN.as_bytes()].concat(),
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
    meta_body.extend_from_slice(&0u32.to_be_bytes()); // full atom version/flags
    meta_body.extend_from_slice(&ilst);
    let mut moov_body = Vec::new();
    moov_body.extend_from_slice(&mp4_silent_trak());
    moov_body.extend_from_slice(&mp4_atom(b"udta", &mp4_atom(b"meta", &meta_body)));

    let mut out = mp4_atom(b"ftyp", &ftyp);
    out.extend_from_slice(&mp4_atom(b"moov", &moov_body));
    std::fs::write(path, out).unwrap();
}

/// A FLAC carrying the vendored Markers2 and BeatGrid carrier values.
pub(crate) fn flac_serato_carrier(path: &Path) {
    let markers2 = serato_fixture("flac/markers2/hocues-and-loops.octet-stream");
    let grid = serato_fixture("flac/beatgrid/analyzed.octet-stream");
    write_flac_comments(
        path,
        &[
            ("SERATO_MARKERS_V2", markers2.as_slice()),
            ("SERATO_BEATGRID", grid.as_slice()),
        ],
    );
}

/// An MP4/M4A carrying the vendored Markers2, legacy markers and BeatGrid
/// carrier values, in the shape Serato itself writes.
pub(crate) fn mp4_serato_carrier(path: &Path) {
    let markers2 = serato_fixture("mp4/markers2/hotcues-and-loops.octet-stream");
    let legacy = serato_fixture("mp4/markers_/hotcues-and-loops.octet-stream");
    let grid = serato_fixture("mp4/beatgrid/analyzed.octet-stream");
    write_mp4_serato(
        path,
        &[
            (codec::serato::SERATO_MARKERS_V2_ATOM, markers2.as_slice()),
            (codec::serato::SERATO_MARKERS_ATOM, legacy.as_slice()),
            (codec::serato::SERATO_BEATGRID_ATOM, grid.as_slice()),
        ],
    );
}

pub(crate) fn serato_track_id(path: &Path) -> TrackId {
    LibraryManager::track_id_for(&crate::normalize_path(path).unwrap())
}

pub(crate) fn stored_grid(lib: &LibraryManager, id: &TrackId) -> crate::CanonicalBeatGrid {
    crate::beat_grid::get_track_beat_grid(&lib.db, id)
        .unwrap()
        .expect("stored canonical grid")
}

/// Independent decode of the native grid wire format, straight from the fixture
/// bytes: `(position_seconds, beats_to_next_or_bits)` per marker.
fn wire_grid_markers(payload: &[u8]) -> Vec<(f64, u32)> {
    let count = u32::from_be_bytes(payload[2..6].try_into().unwrap()) as usize;
    (0..count)
        .map(|index| {
            let marker = &payload[6 + index * 8..6 + (index + 1) * 8];
            (
                f64::from(f32::from_be_bytes(marker[0..4].try_into().unwrap())),
                u32::from_be_bytes(marker[4..8].try_into().unwrap()),
            )
        })
        .collect()
}

#[test]
fn serato_import_persists_cues_grid_and_colour() {
    let dir = tempfile::tempdir().unwrap();
    let wav = dir.path().join("tea leaves.wav");
    write_tagged_wav(&wav, &tea_leaves_tag());

    let lib = LibraryManager::open_in_memory(LibraryConfig::default()).unwrap();
    let source = lib.import_file_path(&wav).unwrap();
    let metadata = source.metadata();
    // Mixed In Key's `5A` becomes the ordinary musical key, and the native grid
    // owns BPM (the fixture carries no TBPM at all).
    assert_eq!(metadata.key.as_deref(), Some("Cm"));
    assert_eq!(metadata.bpm, Some(79.0));
    assert_eq!(metadata.color_rgb, Some(0x00FF_FFFF));
    assert_eq!(
        metadata.color_label, None,
        "white is a real colour, not a palette label"
    );

    let cues = list_hot_cues(&lib.db, source.id()).unwrap();
    let expected = [
        (0u8, 510i32, "#CC0000", "Energy 8"),
        (1, 12_661, "#CC8800", "Energy 7"),
        (2, 30_888, "#0000CC", "Energy 7"),
        (3, 55_190, "#CCCC00", "Energy 7"),
        (4, 85_568, "#00CC00", "Energy 7"),
        (5, 146_323, "#CC00CC", "Energy 7"),
        (6, 158_475, "#00CCCC", "Energy 7"),
        (7, 182_777, "#8800CC", "Energy 4"),
    ];
    assert_eq!(cues.len(), expected.len());
    for (cue, (slot, position, color, label)) in cues.iter().zip(expected) {
        assert_eq!(cue.slot_index, slot);
        assert_eq!(cue.position_ms, position);
        assert_eq!(cue.color.as_deref(), Some(color));
        assert_eq!(cue.label.as_deref(), Some(label));
        assert_eq!(cue.loop_length_beats, None);
    }
    assert!(list_loops(&lib.db, source.id()).unwrap().is_empty());

    let grid = stored_grid(&lib, source.id());
    assert_eq!(grid.source, crate::SOURCE_IMPORT);
    assert_eq!(grid.segments.len(), 1);
    assert_eq!(grid.segments[0].start_time_ms, 3_192);
    assert_eq!(grid.segments[0].bpm, 79.0);
    assert_eq!(grid.segments[0].beats_to_next, None);
    assert_eq!(grid.segments[0].beats_per_bar, 4);
    assert_eq!(grid.segments[0].beat_unit, 4);
}

#[test]
fn serato_import_survives_a_database_reopen() {
    let dir = tempfile::tempdir().unwrap();
    let wav = dir.path().join("reopen.wav");
    write_tagged_wav(&wav, &tea_leaves_tag());
    let db_path = dir.path().join("library.db");
    let id;
    {
        let lib = LibraryManager::open(&db_path, LibraryConfig::default()).unwrap();
        id = lib.import_file_path(&wav).unwrap().id().clone();
    }
    let lib = LibraryManager::open(&db_path, LibraryConfig::default()).unwrap();
    assert_eq!(list_hot_cues(&lib.db, &id).unwrap().len(), 8);
    assert_eq!(stored_grid(&lib, &id).segments[0].bpm, 79.0);
    let stored = lib.get_track(&id).unwrap().unwrap();
    assert_eq!(stored.metadata().color_rgb, Some(0x00FF_FFFF));
    assert_eq!(stored.metadata().key.as_deref(), Some("Cm"));
}

#[test]
fn serato_import_is_container_independent() {
    let dir = tempfile::tempdir().unwrap();
    let tag = tea_leaves_tag();
    let wav = dir.path().join("same.wav");
    let aiff = dir.path().join("same.aiff");
    let mp3 = dir.path().join("same.mp3");
    write_tagged_wav(&wav, &tag);
    write_tagged_aiff(&aiff, &tag);
    write_tagged_mp3(&mp3, &tag);

    let mut shapes = Vec::new();
    for path in [&wav, &aiff, &mp3] {
        let lib = LibraryManager::open_in_memory(LibraryConfig::default()).unwrap();
        let source = lib.import_file_path(path).unwrap();
        let cues: Vec<(u8, i32, Option<String>, Option<String>)> =
            list_hot_cues(&lib.db, source.id())
                .unwrap()
                .into_iter()
                .map(|cue| (cue.slot_index, cue.position_ms, cue.color, cue.label))
                .collect();
        let grid = stored_grid(&lib, source.id());
        shapes.push((
            cues,
            grid.segments
                .iter()
                .map(|segment| (segment.start_time_ms, segment.bpm))
                .collect::<Vec<_>>(),
            source.metadata().color_rgb,
            source.metadata().key.clone(),
        ));
    }
    assert_eq!(shapes[0].0.len(), 8);
    assert_eq!(shapes[0], shapes[1], "WAV and AIFF import identically");
    assert_eq!(shapes[0], shapes[2], "MP3 imports identically");
    assert_eq!(shapes[0].3.as_deref(), Some("Cm"));
}

#[test]
fn changing_tempo_grid_imports_as_canonical_segments() {
    let dir = tempfile::tempdir().unwrap();
    let wav = dir.path().join("changing.wav");
    let payload = serato_fixture("beatgrid/manual-beatgrid-changing-tempo.octet-stream");
    write_tagged_wav(&wav, &id3_tag(&[geob_frame("Serato BeatGrid", &payload)]));

    let lib = LibraryManager::open_in_memory(LibraryConfig::default()).unwrap();
    let source = lib.import_file_path(&wav).unwrap();
    let grid = stored_grid(&lib, source.id());

    let before_edit = stored_track_row(&lib, source.id());
    let edit = TrackMetadataEdit {
        title: Some("Must not be saved".into()),
        bpm: Some(80.0),
        key: Some("Am".into()),
        ..TrackMetadataEdit::default()
    };
    assert!(lib.update_track_metadata(source.id(), edit).is_err());
    assert_eq!(stored_track_row(&lib, source.id()), before_edit);
    assert_eq!(stored_grid(&lib, source.id()), grid);

    // Expected values are computed here from the fixture's raw wire bytes, not
    // from the reader's own decoded output.
    let markers = wire_grid_markers(&payload);
    assert_eq!(markers.len(), 8);
    let expected_starts: Vec<i64> = markers
        .iter()
        .map(|(seconds, _)| (seconds * 1000.0).round() as i64)
        .collect();
    assert_eq!(
        expected_starts,
        vec![71, 16_470, 36_892, 239_980, 244_096, 301_660, 350_927, 424_703]
    );
    assert_eq!(grid.segments.len(), markers.len());
    let mut cumulative = 0i64;
    for (index, segment) in grid.segments.iter().enumerate() {
        assert_eq!(segment.segment_index, index as i32);
        assert_eq!(segment.start_time_ms, expected_starts[index]);
        assert_eq!(segment.start_beat_index, cumulative);
        let (_, value) = markers[index];
        if index + 1 == markers.len() {
            assert_eq!(segment.beats_to_next, None);
            assert_eq!(
                segment.bpm,
                f64::from(f32::from_bits(value)),
                "terminal BPM comes from the wire float"
            );
            assert_eq!(segment.bpm, 116.995_559_692_382_81);
        } else {
            assert_eq!(segment.beats_to_next, Some(i64::from(value)));
            let span = markers[index + 1].0 - markers[index].0;
            let expected_bpm = 60.0 * f64::from(value) / span;
            assert!(
                (segment.bpm - expected_bpm).abs() < 1e-9,
                "segment {index} bpm {} != {expected_bpm}",
                segment.bpm
            );
            cumulative += i64::from(value);
        }
        assert_eq!(segment.beats_per_bar, 4);
        assert_eq!(segment.beat_unit, 4);
    }
    // The mirror column carries the first segment's tempo, and the deck reads it.
    assert_eq!(source.metadata().bpm, Some(grid.segments[0].bpm));
    assert_eq!(
        lib.get_track(source.id()).unwrap().unwrap().metadata().bpm,
        Some(grid.segments[0].bpm)
    );
}

#[test]
fn saved_loops_import_as_saved_loops_not_cues() {
    let dir = tempfile::tempdir().unwrap();
    let wav = dir.path().join("loops.wav");
    write_tagged_wav(
        &wav,
        &id3_tag(&[geob_frame(
            "Serato Markers2",
            &serato_fixture("markers2/saved-loops.octet-stream"),
        )]),
    );

    let lib = LibraryManager::open_in_memory(LibraryConfig::default()).unwrap();
    let source = lib.import_file_path(&wav).unwrap();
    let loops = list_loops(&lib.db, source.id()).unwrap();
    assert_eq!(loops.len(), 4);
    for (index, saved) in loops.iter().enumerate() {
        assert_eq!(usize::from(saved.slot_index), index);
        assert_eq!(saved.in_ms, 0);
        assert_eq!(saved.out_ms, 2_086);
        assert_eq!(saved.color.as_deref(), Some("#27AAE1"));
        assert!(!saved.auto_saved, "imported loops are not loop memory");
    }
    assert_eq!(loops[3].label.as_deref(), Some("Test"));
    assert!(list_hot_cues(&lib.db, source.id()).unwrap().is_empty());
}

#[test]
fn malformed_auxiliary_metadata_never_fails_an_import() {
    let dir = tempfile::tempdir().unwrap();
    let wav = dir.path().join("broken.wav");
    write_tagged_wav(
        &wav,
        &id3_tag(&[
            geob_frame("Serato Markers2", b"\x01\x01@@@"),
            geob_frame("Serato Markers_", b"\x02\x05garbage"),
            geob_frame("Serato BeatGrid", b"\x01\x00\xff\xff\xff\xff"),
            geob_frame("CuePoints", b"not json"),
        ]),
    );

    let lib = LibraryManager::open_in_memory(LibraryConfig::default()).unwrap();
    let source = lib.import_file_path(&wav).unwrap();
    assert_eq!(source.metadata().title.as_deref(), Some("broken"));
    assert!(list_hot_cues(&lib.db, source.id()).unwrap().is_empty());
    assert!(list_loops(&lib.db, source.id()).unwrap().is_empty());
    assert!(crate::beat_grid::get_track_beat_grid(&lib.db, source.id())
        .unwrap()
        .is_none());
    assert_eq!(source.metadata().color_rgb, None);
}

#[test]
fn rescan_never_resurrects_deleted_imported_cues_or_loops() {
    let dir = tempfile::tempdir().unwrap();
    let wav = dir.path().join("deleted.wav");
    write_tagged_wav(&wav, &tea_leaves_tag());
    let tag = id3_tag(&[geob_frame(
        "Serato Markers2",
        &serato_fixture("markers2/saved-loops.octet-stream"),
    )]);
    let loops_wav = dir.path().join("loopfile.wav");
    write_tagged_wav(&loops_wav, &tag);

    let lib = LibraryManager::open_in_memory(LibraryConfig::default()).unwrap();
    let cues_id = lib.import_file_path(&wav).unwrap().id().clone();
    let loops_id = lib.import_file_path(&loops_wav).unwrap().id().clone();
    assert_eq!(list_hot_cues(&lib.db, &cues_id).unwrap().len(), 8);
    assert_eq!(list_loops(&lib.db, &loops_id).unwrap().len(), 4);

    for slot in 0..8u8 {
        delete_hot_cue(&lib.db, &cues_id, slot).unwrap();
    }
    for slot in 0..4u8 {
        delete_loop(&lib.db, &loops_id, slot).unwrap();
    }

    // Rescan, a second import, and a deck load must not bring them back: the
    // per-file adoption marker (#743) makes the file's embedded data a one-time
    // backfill, not something discovery re-applies.
    lib.refresh_file_source(&wav).unwrap();
    lib.import_file_path(&wav).unwrap();
    let library = std::sync::Mutex::new(lib);
    LibraryManager::prepare_file_path_for_playback(&library, &wav).unwrap();
    let lib = library.into_inner().unwrap();
    assert!(list_hot_cues(&lib.db, &cues_id).unwrap().is_empty());
    assert!(list_loops(&lib.db, &loops_id).unwrap().is_empty());
    // The imported grid is not deleted by cue edits and stays in place.
    assert_eq!(stored_grid(&lib, &cues_id).segments.len(), 1);
}

#[test]
fn adapter_import_adopts_a_readable_file_once() {
    let dir = tempfile::tempdir().unwrap();
    let wav = dir.path().join("known.wav");
    write_tagged_wav(&wav, &tea_leaves_tag());

    let mut lib = LibraryManager::open_in_memory(LibraryConfig::default()).unwrap();
    // A metadata-only adapter import still owns the file's vendor state: a
    // readable supported file is adopted opportunistically (#743), while an
    // absent or unreadable one stays pending.
    let metadata = crate::tags::read_tags(&wav).unwrap();
    let imported = WritableLibrary::import_track(&mut lib, &wav, &metadata).unwrap();
    assert!(imported.created);
    let id = imported.source.id().clone();
    assert_eq!(list_hot_cues(&lib.db, &id).unwrap().len(), 8);
    assert!(crate::beat_grid::get_track_beat_grid(&lib.db, &id)
        .unwrap()
        .is_some());
    let state = lib.serato_adoption_state(&id).unwrap();
    assert!(state.imported_at.is_some());
    assert_eq!(
        state.adopted_kinds,
        crate::SERATO_KIND_CUES
            | crate::SERATO_KIND_LOOPS
            | crate::SERATO_KIND_GRID
            | crate::SERATO_KIND_COLOUR
    );

    // A later refresh keeps the rows and the marker unchanged.
    lib.refresh_file_source(&wav).unwrap();
    assert_eq!(list_hot_cues(&lib.db, &id).unwrap().len(), 8);
    assert_eq!(lib.serato_adoption_state(&id).unwrap(), state);

    // The reader stays independently callable for the writer work in #548.
    let payload = codec::read_file_serato(&wav).unwrap();
    assert_eq!(payload.cues.len(), 8);
}

#[test]
fn refresh_preserves_a_stored_colour_pair_and_editor_rating() {
    let dir = tempfile::tempdir().unwrap();
    let wav = dir.path().join("refresh-colour.wav");
    write_tagged_wav(&wav, &id3_tag(&[]));

    let mut lib = LibraryManager::open_in_memory(LibraryConfig::default()).unwrap();
    // An importer hands over a palette label with its exact swatch.
    let metadata = TrackMetadata {
        color_label: Some(library_core::ColorLabel::Pink),
        color_rgb: Some(library_core::ColorLabel::Pink.rgb()),
        ..TrackMetadata::default()
    };
    let imported = WritableLibrary::import_track(&mut lib, &wav, &metadata).unwrap();
    let id = imported.source.id().clone();
    // The editor rates the track and leaves the colour alone, as the UI does.
    lib.update_track_metadata(
        &id,
        TrackMetadataEdit {
            rating: Some(5),
            color_label: Some(library_core::ColorLabel::Pink),
            ..TrackMetadataEdit::default()
        },
    )
    .unwrap();

    lib.refresh_file_source(&wav).unwrap();

    let stored = lib.get_track(&id).unwrap().unwrap();
    let metadata = stored.metadata();
    assert_eq!(
        metadata.color_label,
        Some(library_core::ColorLabel::Pink),
        "the stored label survives a refresh"
    );
    assert_eq!(
        metadata.color_rgb,
        Some(library_core::ColorLabel::Pink.rgb()),
        "its exact swatch survives too"
    );
    assert_eq!(metadata.rating, Some(5), "the editor rating is kept");
}

#[test]
fn file_import_reports_added_then_updated() {
    use std::sync::Mutex;

    let dir = tempfile::tempdir().unwrap();
    let wav = dir.path().join("outcome.wav");
    write_tagged_wav(&wav, &tea_leaves_tag());
    let library = Mutex::new(LibraryManager::open_in_memory(LibraryConfig::default()).unwrap());

    assert!(matches!(
        LibraryManager::import_file_off_mutex(&library, &wav).unwrap(),
        FileImportOutcome::Added
    ));
    assert!(matches!(
        LibraryManager::import_file_off_mutex(&library, &wav).unwrap(),
        FileImportOutcome::Updated
    ));
}

#[test]
fn off_mutex_folder_sync_imports_embedded_data() {
    use std::sync::Mutex;

    let dir = tempfile::tempdir().unwrap();
    let wav = dir.path().join("synced.wav");
    write_tagged_wav(&wav, &tea_leaves_tag());
    let id = serato_track_id(&wav);

    let library = Mutex::new(LibraryManager::open_in_memory(LibraryConfig::default()).unwrap());
    let folder_id = {
        let mut lib = library.lock().unwrap();
        lib.add_collection(&NewCollection::folder_named(dir.path(), "Music"))
            .unwrap()
            .id
    };
    LibraryManager::sync_collection_off_mutex(&library, Some(&folder_id)).unwrap();

    let lib = library.into_inner().unwrap();
    assert_eq!(list_hot_cues(&lib.db, &id).unwrap().len(), 8);
    assert_eq!(stored_grid(&lib, &id).segments[0].bpm, 79.0);
    let source = lib.get_track(&id).unwrap().unwrap();
    assert_eq!(source.metadata().color_rgb, Some(0x00FF_FFFF));
}

#[test]
fn database_errors_roll_back_the_whole_new_track() {
    let dir = tempfile::tempdir().unwrap();
    let wav = dir.path().join("atomic.wav");
    write_tagged_wav(&wav, &tea_leaves_tag());
    let id = serato_track_id(&wav);

    let lib = LibraryManager::open_in_memory(LibraryConfig::default()).unwrap();
    {
        use sea_orm::EntityName;
        let cues = crate::entity::track_hot_cue::Entity.table_name();
        exec_raw(
            &lib.db,
            format!(
                "CREATE TRIGGER {REJECT_HOT_CUE_TRIGGER} BEFORE INSERT ON {cues} \
                 BEGIN SELECT RAISE(ABORT, 'injected cue failure'); END;"
            ),
        );
    }

    let err = lib
        .import_file_path(&wav)
        .expect_err("the auxiliary insert failure must propagate");
    assert!(
        format!("{err}").contains("injected cue failure"),
        "unexpected error: {err}"
    );
    // Nothing survives: no track row, cue, loop or grid.
    assert!(lib.get_track(&id).unwrap().is_none(), "no new track row");
    assert!(list_hot_cues(&lib.db, &id).unwrap().is_empty());
    assert!(list_loops(&lib.db, &id).unwrap().is_empty());
    assert!(crate::beat_grid::get_track_beat_grid(&lib.db, &id)
        .unwrap()
        .is_none());

    exec_raw(&lib.db, format!("DROP TRIGGER {REJECT_HOT_CUE_TRIGGER}"));
    let source = lib.import_file_path(&wav).unwrap();
    assert_eq!(source.id(), &id);
    assert_eq!(list_hot_cues(&lib.db, &id).unwrap().len(), 8);
    assert_eq!(stored_grid(&lib, &id).segments.len(), 1);
}

#[test]
fn discovery_and_playback_leave_the_source_file_untouched() {
    let dir = tempfile::tempdir().unwrap();
    let wav = dir.path().join("untouched.wav");
    write_tagged_wav(&wav, &tea_leaves_tag());
    let before = std::fs::read(&wav).unwrap();

    let lib = LibraryManager::open_in_memory(LibraryConfig::default()).unwrap();
    lib.import_file_path(&wav).unwrap();
    lib.refresh_file_source(&wav).unwrap();
    let _ = codec::read_file_serato(&wav).unwrap();
    let library = std::sync::Mutex::new(lib);
    LibraryManager::prepare_file_path_for_playback(&library, &wav).unwrap();
    drop(library);

    assert_eq!(std::fs::read(&wav).unwrap(), before, "no tag write-back");
}

#[test]
fn legacy_databases_gain_the_nullable_colour_column() {
    let dir = tempfile::tempdir().unwrap();
    let db_path = dir.path().join("legacy.db");
    let wav = dir.path().join("labelled.wav");
    write_minimal_wav(&wav);
    let id;
    {
        let mut lib = LibraryManager::open(&db_path, LibraryConfig::default()).unwrap();
        let metadata = TrackMetadata {
            color_label: Some(library_core::ColorLabel::Aqua),
            ..TrackMetadata::default()
        };
        id = WritableLibrary::import_track(&mut lib, &wav, &metadata)
            .unwrap()
            .source
            .id()
            .clone();
    }
    {
        // Emulate a database written before the column existed. Raw SQLite drops
        // the column and forgets only the baseline, so the baseline runs again on
        // reopen while the already-applied beat-grid backfill stays recorded.
        use sea_orm::ColumnTrait;

        let (table, column) = crate::entity::tracks::Column::ColorRgb.as_column_ref();
        emulate_prebaseline(&db_path, &[(table.to_string(), column.to_string())]);
    }

    let lib = LibraryManager::open(&db_path, LibraryConfig::default()).unwrap();
    let stored = lib.get_track(&id).unwrap().unwrap();
    assert_eq!(
        stored.metadata().color_label,
        Some(library_core::ColorLabel::Aqua),
        "the existing label survives the baseline migration"
    );
    assert_eq!(stored.metadata().color_rgb, None);
    drop(lib);

    let conn = rusqlite::Connection::open(&db_path).unwrap();
    let count_sql = format!(
        "SELECT COUNT(*) FROM {} WHERE {} = ?1",
        crate::db::SEAQL_MIGRATIONS_TABLE,
        crate::migrations::VERSION_COLUMN
    );
    let ledger_count = |version: &str| -> i64 {
        conn.query_row(&count_sql, [version], |row| row.get(0))
            .unwrap()
    };
    assert_eq!(
        ledger_count(crate::migrations::BASELINE_VERSION),
        1,
        "the baseline is recorded again"
    );
    assert_eq!(
        ledger_count(crate::migrations::BACKFILL_VERSION),
        1,
        "the applied backfill row is kept"
    );
}

#[test]
#[cfg(feature = "analysis")]
fn imported_grid_survives_rescan_playback_and_forced_analysis() {
    let dir = tempfile::tempdir().unwrap();
    let wav = dir.path().join("grid.wav");
    let vendor_grid = geob_frame(
        "Serato BeatGrid",
        &serato_fixture("beatgrid/manual-beatgrid-changing-tempo.octet-stream"),
    );
    let mik_key = geob_frame("Key", &mik_key_body("5A"));
    write_tagged_wav(&wav, &id3_tag(&[vendor_grid.clone(), mik_key.clone()]));

    let lib = LibraryManager::open_in_memory(LibraryConfig::default()).unwrap();
    let source = lib.import_file_path(&wav).unwrap();
    let id = source.id().clone();
    let before = stored_grid(&lib, &id).segments;
    let imported_bpm = before[0].bpm;
    assert_track_ownership(
        &lib,
        &id,
        Some(imported_bpm),
        crate::SOURCE_IMPORT,
        Some("Cm"),
        Some(crate::SOURCE_IMPORT),
    );

    // Ordinary tags arriving later must not replace the adopted key or grid mirror.
    write_tagged_wav(
        &wav,
        &id3_tag(&[
            vendor_grid,
            mik_key,
            id3_frame(b"TBPM", b"\x0095"),
            id3_frame(b"TKEY", b"\0Em"),
        ]),
    );
    let computed = detector_fixture(&wav, 117.0, "F#m", false);
    assert_eq!(computed.tag_metadata.bpm, Some(95.0));
    assert_eq!(computed.tag_metadata.key.as_deref(), Some("Em"));

    lib.refresh_file_source(&wav).unwrap();
    assert_eq!(stored_grid(&lib, &id).segments, before, "rescan");
    assert_track_ownership(
        &lib,
        &id,
        Some(imported_bpm),
        crate::SOURCE_IMPORT,
        Some("Cm"),
        Some(crate::SOURCE_IMPORT),
    );

    let library = std::sync::Mutex::new(lib);
    LibraryManager::prepare_file_path_for_playback(&library, &wav).unwrap();
    let lib = library.into_inner().unwrap();
    assert_eq!(stored_grid(&lib, &id).segments, before, "deck load");

    lib.persist_file_analysis(&wav, &computed, false).unwrap();
    assert_track_ownership(
        &lib,
        &id,
        Some(imported_bpm),
        crate::SOURCE_IMPORT,
        Some("Cm"),
        Some(crate::SOURCE_IMPORT),
    );
    let after = stored_grid(&lib, &id);
    assert_eq!(after.source, crate::SOURCE_IMPORT, "non-forced keeps it");
    assert_eq!(after.segments, before, "never replaced by an even grid");
    let starts: Vec<i64> = after.segments.iter().map(|s| s.start_time_ms).collect();
    assert_eq!(
        starts,
        vec![71, 16_470, 36_892, 239_980, 244_096, 301_660, 350_927, 424_703]
    );

    // An adopted grid is authoritative even for an explicit force: replacing it
    // would undo adoption and flatten the file's own BPM mirror (#743).
    let forced_result = ComputedFileAnalysis {
        force: true,
        ..computed
    };
    lib.persist_file_analysis(&wav, &forced_result, false)
        .unwrap();
    let forced = stored_grid(&lib, &id);
    assert_eq!(forced.source, crate::SOURCE_IMPORT, "forced keeps it");
    assert_eq!(forced.segments, before, "forced analysis cannot flatten it");
    assert_track_ownership(
        &lib,
        &id,
        Some(imported_bpm),
        crate::SOURCE_IMPORT,
        Some("F#m"),
        Some(crate::SOURCE_ANALYSIS),
    );
}

#[test]
#[cfg(feature = "analysis")]
fn mik_key_precedes_analysis_on_first_discovery() {
    let dir = tempfile::tempdir().unwrap();
    let wav = dir.path().join("mik.wav");
    write_tagged_wav(&wav, &id3_tag(&[geob_frame("Key", &mik_key_body("5A"))]));

    let computed = detector_fixture(&wav, 140.0, "F#m", false);
    assert_eq!(computed.tag_metadata.key, None, "no standard key tag");

    let lib = LibraryManager::open_in_memory(LibraryConfig::default()).unwrap();
    let (source, _) = lib.persist_file_analysis(&wav, &computed, false).unwrap();
    assert_eq!(
        source.metadata().key.as_deref(),
        Some("Cm"),
        "Mixed In Key precedes the analyzer on first discovery"
    );
    assert_track_ownership(
        &lib,
        source.id(),
        Some(140.0),
        crate::SOURCE_ANALYSIS,
        Some("Cm"),
        Some(crate::SOURCE_IMPORT),
    );

    // Explicit force retains the current analysis-replacement semantics.
    let dir2 = tempfile::tempdir().unwrap();
    let forced_wav = dir2.path().join("mik-forced.wav");
    write_tagged_wav(
        &forced_wav,
        &id3_tag(&[geob_frame("Key", &mik_key_body("5A"))]),
    );
    let forced = detector_fixture(&forced_wav, 140.0, "F#m", true);
    let lib = LibraryManager::open_in_memory(LibraryConfig::default()).unwrap();
    let (source, _) = lib
        .persist_file_analysis(&forced_wav, &forced, false)
        .unwrap();
    assert_eq!(source.metadata().key.as_deref(), Some("F#m"));
    assert_eq!(source.metadata().bpm, Some(140.0));
}

#[test]
#[cfg(feature = "analysis")]
fn standard_key_beats_the_mixed_in_key_fallback() {
    let dir = tempfile::tempdir().unwrap();
    let wav = dir.path().join("both.wav");
    // TKEY is an ordinary text frame; `Am` must win over MIK's `5A` (Cm).
    let mut tkey = vec![0u8];
    tkey.extend_from_slice(b"Am");
    write_tagged_wav(
        &wav,
        &id3_tag(&[
            id3_frame(b"TKEY", &tkey),
            geob_frame("Key", &mik_key_body("5A")),
        ]),
    );

    let lib = LibraryManager::open_in_memory(LibraryConfig::default()).unwrap();
    let source = lib.import_file_path(&wav).unwrap();
    assert_eq!(source.metadata().key.as_deref(), Some("Am"));
}

#[test]
fn mixed_in_key_energy_import_uses_the_first_valid_carrier() {
    use base64::Engine as _;

    let dir = tempfile::tempdir().unwrap();
    let lib = LibraryManager::open_in_memory(LibraryConfig::default()).unwrap();
    let comment = id3_frame(b"COMM", b"\0eng\x005A - Energy 7");
    let text = id3_frame(b"TXXX", b"\0EnergyLevel\x0010");
    let geob = |json: &[u8]| {
        geob_frame(
            "Energy",
            base64::engine::general_purpose::STANDARD
                .encode(json)
                .as_bytes(),
        )
    };
    let valid_geob = geob(br#"{"energyLevel":7}"#);
    let full_geob = geob(br#"{"energyLevel":6,"source":"mixedinkey","algorithm":13}"#);
    let invalid_geob = geob(br#"{"energyLevel":11}"#);
    let plain_geob = geob_frame("Energy", b" \t{\"energyLevel\":8}\0\0");
    let array_geob = geob(b"[9]");
    let later_marker = id3_frame(b"COMM", b"\0eng\0High energy mix - Energy 7");
    let invalid_text = id3_frame(b"TXXX", b"\0EnergyLevel\x000");
    let invalid_comment = id3_frame(b"COMM", b"\0eng\x005A - Energy 7.5");
    let cases = [
        (vec![valid_geob], Some(7)),
        (vec![comment.clone()], Some(7)),
        (vec![full_geob, text.clone(), comment.clone()], Some(6)),
        (vec![plain_geob, text.clone(), comment.clone()], Some(8)),
        (vec![array_geob, text.clone()], Some(10)),
        (vec![later_marker], Some(7)),
        (vec![invalid_geob, text, comment.clone()], Some(10)),
        (vec![invalid_text, comment], Some(7)),
        (vec![invalid_comment], None),
        (vec![], None),
    ];
    let ordinary_patch = codec::TrackTags {
        title: Some("Edited title".into()),
        ..Default::default()
    };
    for (index, (frames, expected)) in cases.into_iter().enumerate() {
        let path = dir.path().join(format!("energy-{index}.wav"));
        write_tagged_wav(&path, &id3_tag(&frames));
        let imported = lib.import_file_path(&path).unwrap();
        let stored = lib.get_track(imported.id()).unwrap().unwrap();
        assert_eq!(stored.metadata().energy, expected, "case {index}");
        assert!(codec::write_track_tags(&path, &ordinary_patch)
            .unwrap()
            .wrote());
        assert_eq!(
            codec::read_file_tags(&path).unwrap().energy,
            expected,
            "write-back changed the carrier in case {index}"
        );
    }
}

#[test]
fn imported_mixed_in_key_energy_survives_comment_write_back_and_refresh() {
    let dir = tempfile::tempdir().unwrap();
    let path = dir.path().join("energy.wav");
    write_tagged_wav(
        &path,
        &id3_tag(&[id3_frame(b"COMM", b"\0eng\x005A - Energy 7")]),
    );
    let lib = LibraryManager::open_in_memory(LibraryConfig {
        tag_write_back: TagWriteBack::On,
    })
    .unwrap();
    let id = lib.import_file_path(&path).unwrap().id().clone();
    lib.update_track_metadata(
        &id,
        TrackMetadataEdit {
            comment: Some("Peak time".into()),
            ..TrackMetadataEdit::default()
        },
    )
    .unwrap();
    let edited = lib.get_track(&id).unwrap().unwrap();
    let patch = crate::tags::app_managed_tags(edited.metadata());
    assert!(crate::tags::write_back_track_tags(&path, &patch).is_some());
    let tags = codec::read_file_tags(&path).unwrap();
    assert_eq!(tags.comment.as_deref(), Some("Peak time"));
    assert_eq!(tags.energy, None, "write-back must not add an energy tag");

    lib.refresh_file_source(&path).unwrap();
    let stored = lib.get_track(&id).unwrap().unwrap();
    assert_eq!(stored.metadata().energy, Some(7));
    assert_eq!(stored.metadata().comment.as_deref(), Some("Peak time"));
}

#[test]
fn imported_mik_key_survives_a_rescan() {
    let dir = tempfile::tempdir().unwrap();
    let wav = dir.path().join("mik-rescan.wav");
    write_tagged_wav(&wav, &id3_tag(&[geob_frame("Key", &mik_key_body("5A"))]));

    let lib = LibraryManager::open_in_memory(LibraryConfig::default()).unwrap();
    let id = lib.import_file_path(&wav).unwrap().id().clone();
    let key = |lib: &LibraryManager| lib.get_track(&id).unwrap().unwrap().metadata().key.clone();
    assert_eq!(key(&lib).as_deref(), Some("Cm"));
    // A rescan whose ordinary tags carry no key must not erase the imported one.
    lib.refresh_file_source(&wav).unwrap();
    assert_eq!(key(&lib).as_deref(), Some("Cm"));
    lib.import_file_path(&wav).unwrap();
    assert_eq!(key(&lib).as_deref(), Some("Cm"));

    // Nor may a vendor frame that later becomes corrupt or disappears: keeping
    // the stored key never depends on re-reading the frame it came from.
    write_tagged_wav(&wav, &id3_tag(&[geob_frame("Key", b"@@@")]));
    lib.refresh_file_source(&wav).unwrap();
    assert_eq!(key(&lib).as_deref(), Some("Cm"), "corrupt vendor frame");
    write_analysis_wav(&wav);
    lib.refresh_file_source(&wav).unwrap();
    assert_eq!(key(&lib).as_deref(), Some("Cm"), "tag removed entirely");

    // An ordinary tag key still wins, including on later refreshes.
    let tagged = dir.path().join("mik-and-tag.wav");
    let mut tkey = vec![0u8];
    tkey.extend_from_slice(b"Am");
    write_tagged_wav(
        &tagged,
        &id3_tag(&[
            id3_frame(b"TKEY", &tkey),
            geob_frame("Key", &mik_key_body("5A")),
        ]),
    );
    let tagged_id = lib.import_file_path(&tagged).unwrap().id().clone();
    lib.refresh_file_source(&tagged).unwrap();
    assert_eq!(
        lib.get_track(&tagged_id)
            .unwrap()
            .unwrap()
            .metadata()
            .key
            .as_deref(),
        Some("Am")
    );
}

#[test]
#[cfg(feature = "analysis")]
fn imported_mik_key_survives_non_forced_analysis() {
    let dir = tempfile::tempdir().unwrap();
    let wav = dir.path().join("mik-analysis.wav");
    write_tagged_wav(&wav, &id3_tag(&[geob_frame("Key", &mik_key_body("5A"))]));

    let lib = LibraryManager::open_in_memory(LibraryConfig::default()).unwrap();
    let id = lib.import_file_path(&wav).unwrap().id().clone();
    // The vendor frame is gone by the time the deck analyzes the file; the key
    // already on the row still wins without `force`.
    write_analysis_wav(&wav);
    lib.analyze_file_source(&wav, AnalyzeTrackOptions::default())
        .unwrap();
    assert_eq!(
        lib.get_track(&id)
            .unwrap()
            .unwrap()
            .metadata()
            .key
            .as_deref(),
        Some("Cm"),
        "a non-forced analysis must not replace the imported key"
    );
}

#[test]
fn a_key_cleared_in_the_editor_is_not_resurrected() {
    let dir = tempfile::tempdir().unwrap();
    let wav = dir.path().join("mik-cleared.wav");
    write_tagged_wav(&wav, &id3_tag(&[geob_frame("Key", &mik_key_body("5A"))]));

    let lib = LibraryManager::open_in_memory(LibraryConfig::default()).unwrap();
    let id = lib.import_file_path(&wav).unwrap().id().clone();
    assert_eq!(
        lib.get_track(&id)
            .unwrap()
            .unwrap()
            .metadata()
            .key
            .as_deref(),
        Some("Cm")
    );
    // The full-replacement editor write clears the key; a rescan must keep it
    // cleared instead of restoring an empty stored value from the vendor frame.
    lib.update_track_metadata(&id, crate::store::TrackMetadataEdit::default())
        .unwrap();
    lib.refresh_file_source(&wav).unwrap();
    assert_eq!(lib.get_track(&id).unwrap().unwrap().metadata().key, None);
}

#[test]
fn ordinary_bpm_is_kept_without_a_valid_native_grid() {
    let dir = tempfile::tempdir().unwrap();
    let wav = dir.path().join("bpm.wav");
    let mut tbpm = vec![0u8];
    tbpm.extend_from_slice(b"120");
    write_tagged_wav(
        &wav,
        &id3_tag(&[
            id3_frame(b"TBPM", &tbpm),
            // A grid outside the canonical tempo range is omitted.
            geob_frame("Serato BeatGrid", &{
                let mut grid = vec![1u8, 0];
                grid.extend_from_slice(&1u32.to_be_bytes());
                grid.extend_from_slice(&1.0f32.to_be_bytes());
                grid.extend_from_slice(&900.0f32.to_be_bytes());
                grid.push(0x37);
                grid
            }),
        ]),
    );

    let lib = LibraryManager::open_in_memory(LibraryConfig::default()).unwrap();
    let source = lib.import_file_path(&wav).unwrap();
    assert_eq!(source.metadata().bpm, Some(120.0));
    assert!(
        crate::beat_grid::get_track_beat_grid(&lib.db, source.id())
            .unwrap()
            .is_none(),
        "an invalid grid is omitted, not clamped"
    );
}

fn markers2_payload(records: &[(&str, Vec<u8>)]) -> Vec<u8> {
    use base64::Engine as _;
    let mut binary = vec![1u8, 1];
    for (name, payload) in records {
        binary.extend_from_slice(name.as_bytes());
        binary.push(0);
        binary.extend_from_slice(&(payload.len() as u32).to_be_bytes());
        binary.extend_from_slice(payload);
    }
    binary.push(0);
    let mut out = vec![1u8, 1];
    out.extend_from_slice(
        base64::engine::general_purpose::STANDARD
            .encode(&binary)
            .as_bytes(),
    );
    out
}

fn cue_record(slot: u8, position_ms: u32, rgb: [u8; 3], name: &str) -> Vec<u8> {
    let mut out = vec![0, slot];
    out.extend_from_slice(&position_ms.to_be_bytes());
    out.push(0);
    out.extend_from_slice(&rgb);
    out.extend_from_slice(&[0, 0]);
    out.extend_from_slice(name.as_bytes());
    out.push(0);
    out
}

fn loop_record(slot: u8, start_ms: u32, end_ms: u32) -> Vec<u8> {
    let mut out = vec![0, slot];
    out.extend_from_slice(&start_ms.to_be_bytes());
    out.extend_from_slice(&end_ms.to_be_bytes());
    out.extend_from_slice(&[0xFF; 4]);
    out.extend_from_slice(&[0, 0x27, 0xAA, 0xE1]);
    out.extend_from_slice(&[0, 0]);
    out.push(0);
    out
}

#[test]
fn a_valid_native_grid_owns_bpm_over_an_ordinary_tag() {
    let dir = tempfile::tempdir().unwrap();
    let wav = dir.path().join("bpm-grid.wav");
    let mut tbpm = vec![0u8];
    tbpm.extend_from_slice(b"120");
    write_tagged_wav(
        &wav,
        &id3_tag(&[
            id3_frame(b"TBPM", &tbpm),
            geob_frame(
                "Serato BeatGrid",
                &serato_fixture("beatgrid/analyzed.octet-stream"),
            ),
        ]),
    );

    let lib = LibraryManager::open_in_memory(LibraryConfig::default()).unwrap();
    let source = lib.import_file_path(&wav).unwrap();
    assert_eq!(source.metadata().bpm, Some(115.0), "grid owns BPM");
    let grid = stored_grid(&lib, source.id());
    assert_eq!(grid.segments[0].bpm, 115.0);
    assert_eq!(
        lib.get_track(source.id()).unwrap().unwrap().metadata().bpm,
        Some(115.0)
    );

    // The deck reads the same canonical BPM, not the tag's 120.
    let id = source.id().clone();
    let library = std::sync::Mutex::new(lib);
    let prepared = LibraryManager::prepare_track_for_playback(&library, &id).unwrap();
    assert_eq!(prepared.source.metadata().bpm, Some(115.0));
}

#[test]
fn out_of_range_imported_times_are_skipped_not_clamped() {
    let dir = tempfile::tempdir().unwrap();
    let wav = dir.path().join("ranges.wav");
    let within = i32::MAX as u32 - 1;
    let payload = markers2_payload(&[
        ("COLOR", vec![0, 0xFF, 0xFF, 0xFF]),
        // Fits, and must import unchanged.
        ("CUE", cue_record(0, 1_000, [0xCC, 0x00, 0x00], "ok")),
        // Does not fit the canonical i32 millisecond range.
        (
            "CUE",
            cue_record(1, 0xFFFF_FFF0, [0x00, 0xCC, 0x00], "huge"),
        ),
        ("CUE", cue_record(2, within, [0x00, 0x00, 0xCC], "last")),
        ("LOOP", loop_record(0, 0, 2_000)),
        ("LOOP", loop_record(1, 0, 0xFFFF_FFF0)),
    ]);
    write_tagged_wav(&wav, &id3_tag(&[geob_frame("Serato Markers2", &payload)]));

    let lib = LibraryManager::open_in_memory(LibraryConfig::default()).unwrap();
    let source = lib.import_file_path(&wav).unwrap();
    let cues = list_hot_cues(&lib.db, source.id()).unwrap();
    assert_eq!(
        cues.iter()
            .map(|cue| (cue.slot_index, cue.position_ms))
            .collect::<Vec<_>>(),
        vec![(0, 1_000), (2, i32::MAX - 1)],
        "an unrepresentable position is dropped, never clamped"
    );
    let loops = list_loops(&lib.db, source.id()).unwrap();
    assert_eq!(loops.len(), 1);
    assert_eq!(loops[0].out_ms, 2_000);
}

#[test]
#[cfg(feature = "analysis")]
fn analysis_preserves_an_imported_raw_colour() {
    let dir = tempfile::tempdir().unwrap();
    let wav = dir.path().join("colour-analysis.wav");
    write_tagged_wav(&wav, &tea_leaves_tag());

    let lib = LibraryManager::open_in_memory(LibraryConfig::default()).unwrap();
    let id = lib.import_file_path(&wav).unwrap().id().clone();
    lib.analyze_file_source(&wav, AnalyzeTrackOptions::default())
        .unwrap();
    let stored = lib.get_track(&id).unwrap().unwrap();
    assert_eq!(stored.metadata().color_rgb, Some(0x00FF_FFFF));
    assert_eq!(stored.metadata().color_label, None);

    lib.analyze_file_source(&wav, AnalyzeTrackOptions::force())
        .unwrap();
    let stored = lib.get_track(&id).unwrap().unwrap();
    assert_eq!(stored.metadata().color_rgb, Some(0x00FF_FFFF));
}
