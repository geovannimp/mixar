//! Integration: performance cmds (cue / loop / beat jump / unload) on the bus.

#![allow(clippy::unwrap_used)] // test crate: unwrap on fixtures and helpers
mod common;

use bus_api::BeatGrid;
use bus_api::BeatJump;
use bus_api::BeatSegment;
use bus_api::Command;
use bus_api::ExitLoop;
use bus_api::LoopIn;
use bus_api::LoopOut;
use bus_api::Play;
use bus_api::Seek;
use bus_api::SetAutoLoop;
use bus_api::SetCuePoint;
use bus_api::SetQuantize;
use bus_api::TogglePlay;
use bus_api::Unload;
use common::recv_error;
use common::recv_updated;
use common::recv_updated_where;
use common::short_tone_fixture;
use common::source_with_bpm;
use common::write_two_second_wav;
use common::SHORT_TONE_LEN_MS;
use engine_core::EngineConfig;
use engine_core::EngineSession;
use library::ExportSession;
use library::LibraryConfig;
use library::LibrarySession;
use library::NewCollection;
use library::TrackMetadataEdit;
use library::WritableLibrary;
use library_core::AudioSource;
use library_core::ExportSource;
use library_core::FileAudioSource;
use library_core::Library;
use library_core::TrackExportData;
use library_core::TrackId;
use library_core::TrackMetadata;
use rusqlite::Connection;
use std::path::Path;
use std::sync::Arc;
use std::sync::Mutex;

/// Audit table owned by the library. `library::db::TRACK_ANALYSIS_TABLE` is
/// crate-private, so this fixture keeps one local copy instead of repeating
/// the name in each statement.
const TRACK_ANALYSIS: &str = "track_analysis";

fn loop_in_cmd(position_ms: i32) -> Command {
    Command::LoopIn(LoopIn {
        deck: 0,
        position_ms,
    })
}

fn loop_out_cmd(position_ms: i32) -> Command {
    Command::LoopOut(LoopOut {
        deck: 0,
        position_ms,
    })
}

fn null_session_loaded() -> EngineSession {
    let config = EngineConfig {
        backend: "null".to_string(),
        ..Default::default()
    };
    let session = EngineSession::new(config).expect("session");
    session.with_engine(|engine| engine.start()).expect("start");
    session
        .with_engine(|engine| {
            engine.load_track(0, source_with_bpm("perf.wav", 120.0))?;
            Ok(())
        })
        .expect("load");
    session
}

#[test]
fn set_auto_loop_publishes_active_loop() {
    let session = null_session_loaded();
    let mut evt = session.subscribe_evt_all("test").expect("sub");

    session
        .publish_cmd(Command::SetAutoLoop(SetAutoLoop {
            deck: 0,
            beats: 4.0,
        }))
        .expect("auto loop");

    let update = recv_updated(&mut evt);
    let region = update.active_loop.expect("loop region");
    assert!(region.active);
    assert!(region.out_ms > region.in_ms);
}

#[test]
fn set_auto_loop_snaps_in_to_nearest_beat_even_when_quantize_off() {
    let session = null_session_loaded();
    let mut evt = session.subscribe_evt_all("test").expect("sub");

    session
        .publish_cmd(Command::SetQuantize(SetQuantize {
            deck: 0,
            enabled: false,
        }))
        .expect("quantize off");
    let _ = recv_updated(&mut evt);

    // Fixture is 250 ms; 120 BPM → 500 ms/beat. 100 ms snaps down to 0.
    session
        .publish_cmd(Command::Seek(Seek {
            deck: 0,
            position_ms: 100,
        }))
        .expect("seek");
    let _ = recv_updated(&mut evt);

    session
        .publish_cmd(Command::SetAutoLoop(SetAutoLoop {
            deck: 0,
            beats: 1.0,
        }))
        .expect("auto loop");
    let update = recv_updated(&mut evt);
    let region = update.active_loop.expect("loop region");
    assert_eq!(region.in_ms, 0);
    assert!(region.out_ms > region.in_ms);
}

#[test]
fn set_quantize_and_cue_point_roundtrip() {
    let session = null_session_loaded();
    let mut evt = session.subscribe_evt_all("test").expect("sub");

    session
        .publish_cmd(Command::SetQuantize(SetQuantize {
            deck: 0,
            enabled: false,
        }))
        .expect("quantize");
    let q = recv_updated(&mut evt);
    assert!(!q.quantize);

    session
        .publish_cmd(Command::SetCuePoint(SetCuePoint { deck: 0 }))
        .expect("cue");
    let cue = recv_updated(&mut evt);
    assert!(cue.cue_point_ms.is_some());

    session.publish_cmd(loop_in_cmd(0)).expect("loop in");
    let loop_in = recv_updated(&mut evt);
    assert!(loop_in.active_loop.is_none());
    assert!(loop_in.pending_loop_in_ms.is_some());

    session
        .publish_cmd(Command::BeatJump(BeatJump {
            deck: 0,
            beats: 1.0,
        }))
        .expect("jump");
    let jumped = recv_updated(&mut evt);
    // Quantize is off, so no snapping: 1 beat at 120 BPM = 60/120 s = 500 ms,
    // jumped forward from position 0. (A seek is not clamped to the 0.25 s
    // fixture length — see `DspDeck::seek_ms_inner`.)
    assert_eq!(jumped.position_ms, Some(500));
}

#[test]
fn loop_in_preserves_exact_position_when_quantize_off() {
    let session = null_session_loaded();
    let mut evt = session.subscribe_evt_all("test").expect("sub");

    session
        .publish_cmd(Command::SetQuantize(SetQuantize {
            deck: 0,
            enabled: false,
        }))
        .expect("quantize off");
    let _ = recv_updated(&mut evt);

    session.publish_cmd(loop_in_cmd(123)).expect("loop in");
    let loop_in = recv_updated(&mut evt);
    assert!(loop_in.active_loop.is_none());
    assert_eq!(loop_in.pending_loop_in_ms, Some(123));
}

#[test]
fn loop_in_snaps_when_quantize_on() {
    let session = null_session_loaded();
    let mut evt = session.subscribe_evt_all("test").expect("sub");

    // 120 BPM → 500 ms/beat; 200 ms → nearest beat 0 (fixture is 250 ms).
    session.publish_cmd(loop_in_cmd(200)).expect("loop in");
    let loop_in = recv_updated(&mut evt);
    assert_eq!(loop_in.pending_loop_in_ms, Some(0));
}

fn grid_at(first_beat_ms: i64, bpm: f64) -> BeatGrid {
    BeatGrid {
        source: "analysis".into(),
        covered_to_ms: None,
        segments: vec![BeatSegment {
            segment_index: 0,
            start_time_ms: first_beat_ms,
            bpm,
            beats_per_bar: 4,
            beat_unit: 4,
            start_beat_index: 0,
            beats_to_next: None,
            downbeat_offset_beats: 0,
        }],
    }
}

fn phase_grid(first_beat_secs: f32) -> BeatGrid {
    grid_at((f64::from(first_beat_secs) * 1000.0).round() as i64, 120.0)
}

fn import_two_second_wav(session: &LibrarySession, media_dir: &Path) -> TrackId {
    std::fs::create_dir_all(media_dir).unwrap();
    write_two_second_wav(&media_dir.join("song.wav"));
    let library = session.library();
    let mut lib = library.lock().unwrap();
    let folder = lib
        .add_collection(&NewCollection::folder(media_dir))
        .unwrap();
    lib.sync_collection(Some(&folder.id)).unwrap();
    let tracks = lib.list_collection_tracks(&folder.id).unwrap();
    assert_eq!(tracks.len(), 1);
    tracks[0].id().clone()
}

fn assert_exported_hot_loop(data: &TrackExportData, beats: u32, end_ms: u32) {
    let cue = data
        .cues
        .iter()
        .find(|cue| cue.hot_cue_slot == Some(0))
        .expect("exported hot cue");
    assert_eq!(cue.position_ms, 100);
    assert_eq!(cue.loop_length_beats, Some(beats));
    assert_eq!(cue.loop_end_ms, Some(end_ms));
}

#[test]
fn canonical_track_facts_drive_deck_and_export_without_analysis_audit_rows() {
    let dir = tempfile::tempdir().unwrap();
    let db_path = dir.path().join("library.sqlite");
    let library_session = LibrarySession::open(&db_path, LibraryConfig::default()).unwrap();
    let track_id = import_two_second_wav(&library_session, &dir.path().join("music"));
    let library = library_session.library();
    {
        let lib = library.lock().unwrap();
        lib.save_track_beat_grid(&track_id, 78.0, 0.1, false)
            .unwrap();
        lib.save_track_cue(&track_id, 100).unwrap();
        lib.save_track_hot_cue(&track_id, 0, 100, Some(1), None, None)
            .unwrap();
    }

    let db = Connection::open(&db_path).unwrap();
    let track_param = [track_id.as_str()];
    // Turn the saved grid into analysis-owned geometry and seed completed
    // canonical facts with no detected key, independently of the audit result
    // and a file-tag value refreshed since the last analysis.
    assert_eq!(
        db.execute(
            "UPDATE track_beat_grid SET source = 'analysis' WHERE track_id = ?1",
            track_param,
        )
        .unwrap(),
        1
    );
    assert_eq!(
        db.execute(
            "UPDATE tracks SET bpm = 78.0, bpm_source = 'analysis', key = NULL,
             loudness_lufs = -14.0, replaygain_track_gain_db = 5.0,
             analysis_completed_at = '1' WHERE id = ?1",
            track_param,
        )
        .unwrap(),
        1
    );
    db.execute(
        &format!(
            "INSERT INTO {TRACK_ANALYSIS}
         (track_id, backend, backend_version, analyzed_at, bpm, sample_rate,
          duration_analyzed_ms, loudness_lufs)
         VALUES (?1, 'fixture', '1', '1', 117.0, 48000, 2000, -23.0)"
        ),
        track_param,
    )
    .unwrap();

    let session = EngineSession::new_with_library_bus(
        EngineConfig {
            backend: "null".to_string(),
            ..Default::default()
        },
        library.clone(),
        library_session.bus(),
    )
    .expect("engine session");
    session.with_engine(|engine| engine.start()).expect("start");

    let assert_deck_and_export = || {
        let snapshot = session
            .with_engine(|engine| {
                engine.load_track_from_library(0, &track_id)?;
                engine.set_deck_quantize(0, true)?;
                Ok(engine.deck_snapshot(0).expect("deck snapshot"))
            })
            .expect("load");
        assert_eq!(snapshot.bpm, Some(78.0));
        assert_eq!(snapshot.loudness_lufs, Some(-14.0));
        assert_eq!(snapshot.pending_loop_in_ms, None);

        let mut evt = session.subscribe_evt_all("canonical-track-facts").unwrap();
        session.publish_cmd(loop_in_cmd(900)).unwrap();
        let update = recv_updated_where(&mut evt, |update| {
            update.deck == 0 && update.pending_loop_in_ms.is_some()
        });
        assert_eq!(update.pending_loop_in_ms, Some(869));

        let source = library
            .lock()
            .unwrap()
            .get_track(&track_id)
            .unwrap()
            .expect("library track");
        let metadata = source.metadata();
        assert_eq!(metadata.bpm, Some(78.0));
        assert_eq!(metadata.loudness_lufs, Some(-14.0));
        assert!(metadata.key.is_none());

        let data = ExportSession::new(&library)
            .export_data(&track_id)
            .unwrap()
            .expect("export data");
        assert_eq!(data.bpm, Some(78.0));
        let grid = data.beat_grid.as_ref().expect("exported grid");
        assert_eq!(grid.beats.len(), 3);
        for (beat, expected) in grid.beats.iter().zip([0.1, 0.869_230_75, 1.638_461_6]) {
            assert!((*beat - expected).abs() < 1e-6, "{beat} != {expected}");
        }
        assert_exported_hot_loop(&data, 1, 869);
    };

    assert_deck_and_export();
    session.with_engine(|engine| engine.unload_deck(0)).unwrap();
    assert_eq!(
        db.execute(
            &format!("DELETE FROM {TRACK_ANALYSIS} WHERE track_id = ?1"),
            track_param
        )
        .unwrap(),
        1
    );
    assert_deck_and_export();

    // Reload must not have silently re-analyzed the keyless track.
    let raw_count: i64 = db
        .query_row(
            &format!("SELECT COUNT(*) FROM {TRACK_ANALYSIS} WHERE track_id = ?1"),
            track_param,
            |row| row.get(0),
        )
        .unwrap();
    assert_eq!(raw_count, 0);
}

#[test]
fn export_uses_track_bpm_for_hot_loops_without_a_grid() {
    let dir = tempfile::tempdir().unwrap();
    let session = LibrarySession::open_in_memory(LibraryConfig::default()).unwrap();
    let track_id = import_two_second_wav(&session, dir.path());
    let library = session.library();
    {
        let lib = library.lock().unwrap();
        lib.update_track_metadata(
            &track_id,
            TrackMetadataEdit {
                bpm: Some(120.0),
                ..Default::default()
            },
        )
        .unwrap();
        lib.save_track_hot_cue(&track_id, 0, 100, Some(2), None, None)
            .unwrap();
    }

    let data = ExportSession::new(&library)
        .export_data(&track_id)
        .unwrap()
        .expect("export data");
    assert_eq!(data.bpm, Some(120.0));
    assert!(data.beat_grid.is_none());
    assert_exported_hot_loop(&data, 2, 1100);
}

#[test]
fn loop_in_snaps_to_first_beat_phase_when_quantize_on() {
    let dir = tempfile::tempdir().unwrap();
    let wav = dir.path().join("song.wav");
    write_two_second_wav(&wav);

    let mut library = library::LibraryManager::open_in_memory(LibraryConfig::default()).unwrap();
    let buses = library::LibraryBuses::new();
    library.set_buses(buses.clone());
    let track_id = {
        let folder = library
            .add_collection(&NewCollection::folder(dir.path()))
            .unwrap();
        library.sync_collection(Some(&folder.id)).unwrap();
        let tracks = library.list_collection_tracks(&folder.id).unwrap();
        let id = tracks[0].id().clone();
        library
            .save_track_beat_grid(&id, 120.0, 0.1, false)
            .expect("save beat grid");
        id
    };
    let library = Arc::new(Mutex::new(library));

    let config = EngineConfig {
        backend: "null".to_string(),
        ..Default::default()
    };
    let session =
        EngineSession::new_with_library_bus(config, library, buses.bus()).expect("engine session");
    session.with_engine(|engine| engine.start()).expect("start");
    session
        .with_engine(|engine| {
            engine.load_track(
                0,
                AudioSource::File(FileAudioSource::new(
                    track_id.clone(),
                    wav.clone(),
                    TrackMetadata {
                        bpm: Some(120.0),
                        ..Default::default()
                    },
                )),
            )?;
            Ok(())
        })
        .expect("load");

    let mut evt = session.subscribe_evt_all("test").expect("sub");

    // Hydrated phase 100 ms; 200 → nearest beat 100 (not 0).
    session.publish_cmd(loop_in_cmd(200)).expect("loop in");
    let loop_in = recv_updated(&mut evt);
    assert_eq!(loop_in.pending_loop_in_ms, Some(100));
}

#[test]
fn loop_out_snaps_to_grid_phase_when_quantize_on() {
    let dir = tempfile::tempdir().unwrap();
    let wav = dir.path().join("song.wav");
    write_two_second_wav(&wav);

    let config = EngineConfig {
        backend: "null".to_string(),
        ..Default::default()
    };
    let session = EngineSession::new(config).expect("session");
    session.with_engine(|engine| engine.start()).expect("start");
    session
        .with_engine(|engine| {
            engine.load_track(
                0,
                AudioSource::File(FileAudioSource::new(
                    TrackId::new("phase-loop.wav"),
                    wav.clone(),
                    TrackMetadata {
                        bpm: Some(120.0),
                        ..Default::default()
                    },
                )),
            )?;
            let changed = engine.apply_track_beat_grid("phase-loop.wav", &phase_grid(0.1));
            assert!(
                !changed.is_empty(),
                "beat grid must apply to loaded deck 0 (track phase-loop.wav)"
            );
            Ok(())
        })
        .expect("load");

    let mut evt = session.subscribe_evt_all("test").expect("sub");

    session.publish_cmd(loop_in_cmd(200)).expect("loop in");
    let _ = recv_updated(&mut evt);

    // Phase 100: beats at 100, 600, 1100…; raw 700 → 600.
    session.publish_cmd(loop_out_cmd(700)).expect("loop out");
    let loop_out = recv_updated(&mut evt);
    let region = loop_out.active_loop.expect("active loop");
    assert_eq!(region.in_ms, 100);
    assert_eq!(region.out_ms, 600);
}

#[test]
fn beat_grid_changed_updates_quantize_phase() {
    let session = null_session_loaded();
    let mut evt = session.subscribe_evt_all("test").expect("sub");

    // Phase 0 initially: 200 → 0.
    session.publish_cmd(loop_in_cmd(200)).expect("loop in");
    let first = recv_updated(&mut evt);
    assert_eq!(first.pending_loop_in_ms, Some(0));

    session
        .with_engine(|engine| {
            let changed = engine.apply_track_beat_grid("perf.wav", &phase_grid(0.1));
            assert!(
                !changed.is_empty(),
                "beat grid must apply to loaded deck 0 (track perf.wav)"
            );
            Ok(())
        })
        .expect("apply grid");

    session
        .publish_cmd(loop_in_cmd(200))
        .expect("loop in after phase");
    let second = recv_updated(&mut evt);
    assert_eq!(second.pending_loop_in_ms, Some(100));
}

#[test]
fn loop_out_completes_pending_and_activates() {
    let session = null_session_loaded();
    let mut evt = session.subscribe_evt_all("test").expect("sub");

    session
        .publish_cmd(Command::SetQuantize(SetQuantize {
            deck: 0,
            enabled: false,
        }))
        .expect("quantize off");
    let _ = recv_updated(&mut evt);

    session.publish_cmd(loop_in_cmd(40)).expect("loop in");
    let _ = recv_updated(&mut evt);

    session.publish_cmd(loop_out_cmd(200)).expect("loop out");
    let loop_out = recv_updated(&mut evt);
    let region = loop_out.active_loop.expect("active after out");
    assert!(region.active);
    assert_eq!(region.in_ms, 40);
    assert_eq!(region.out_ms, 200);
    assert!(loop_out.pending_loop_in_ms.is_none());
}

#[test]
fn loop_out_without_pending_or_active_errors() {
    let session = null_session_loaded();
    let mut evt = session.subscribe_evt_all("test").expect("sub");

    session
        .publish_cmd(loop_out_cmd(1000))
        .expect("loop out cmd");
    let error = recv_error(&mut evt);
    assert!(
        error.message.contains("Set Loop In before Loop Out"),
        "unexpected: {}",
        error.message
    );
}

#[test]
fn exit_loop_clears_pending() {
    let session = null_session_loaded();
    let mut evt = session.subscribe_evt_all("test").expect("sub");

    session.publish_cmd(loop_in_cmd(40)).expect("loop in");
    let _ = recv_updated(&mut evt);

    session
        .publish_cmd(Command::ExitLoop(ExitLoop { deck: 0 }))
        .expect("exit");
    let exit = recv_updated(&mut evt);
    assert!(exit.active_loop.is_none());
    assert!(exit.pending_loop_in_ms.is_none());
}

#[test]
fn pending_loop_in_survives_quantize_toggle() {
    let session = null_session_loaded();
    let mut evt = session.subscribe_evt_all("test").expect("sub");

    session.publish_cmd(loop_in_cmd(200)).expect("loop in");
    let pending = recv_updated(&mut evt);
    assert_eq!(pending.pending_loop_in_ms, Some(0));

    session
        .publish_cmd(Command::SetQuantize(SetQuantize {
            deck: 0,
            enabled: false,
        }))
        .expect("quantize off");
    let after = recv_updated(&mut evt);
    assert_eq!(after.pending_loop_in_ms, Some(0));
}

#[test]
fn loop_out_uses_quantize_at_out_time_not_in_time() {
    let config = EngineConfig {
        backend: "null".to_string(),
        ..Default::default()
    };
    let session = EngineSession::new(config).expect("session");
    session.with_engine(|engine| engine.start()).expect("start");
    // 480 BPM → 125 ms/beat; fits the 250 ms fixture (beats at 0, 125, 250).
    session
        .with_engine(|engine| {
            engine.load_track(0, source_with_bpm("mid-q.wav", 480.0))?;
            Ok(())
        })
        .expect("load");
    let mut evt = session.subscribe_evt_all("test").expect("sub");

    session
        .publish_cmd(Command::SetQuantize(SetQuantize {
            deck: 0,
            enabled: false,
        }))
        .expect("quantize off");
    let _ = recv_updated(&mut evt);

    session.publish_cmd(loop_in_cmd(50)).expect("loop in");
    let pending = recv_updated(&mut evt);
    assert_eq!(pending.pending_loop_in_ms, Some(50));

    session
        .publish_cmd(Command::SetQuantize(SetQuantize {
            deck: 0,
            enabled: true,
        }))
        .expect("quantize on");
    let _ = recv_updated(&mut evt);

    // 200 → nearest beat 250.
    session.publish_cmd(loop_out_cmd(200)).expect("loop out");
    let loop_out = recv_updated(&mut evt);
    let region = loop_out.active_loop.expect("active");
    assert_eq!(region.in_ms, 50);
    assert_eq!(region.out_ms, 250);
    assert!(loop_out.pending_loop_in_ms.is_none());
}

#[test]
fn loop_in_without_bpm_publishes_error_when_quantize_on() {
    let config = EngineConfig {
        backend: "null".to_string(),
        ..Default::default()
    };
    let session = EngineSession::new(config).expect("session");
    session.with_engine(|engine| engine.start()).expect("start");
    session
        .with_engine(|engine| {
            engine.load_track(
                0,
                AudioSource::File(FileAudioSource::new(
                    TrackId::new("no-bpm.wav"),
                    short_tone_fixture(),
                    TrackMetadata::default(),
                )),
            )?;
            Ok(())
        })
        .expect("load");
    let mut evt = session.subscribe_evt_all("test").expect("sub");

    session.publish_cmd(loop_in_cmd(100)).expect("loop in");
    let error = recv_error(&mut evt);
    assert!(
        error.message.contains("Track BPM is required for loop in"),
        "unexpected: {}",
        error.message
    );
}

#[test]
fn loop_in_without_bpm_ok_when_quantize_off() {
    let config = EngineConfig {
        backend: "null".to_string(),
        ..Default::default()
    };
    let session = EngineSession::new(config).expect("session");
    session.with_engine(|engine| engine.start()).expect("start");
    session
        .with_engine(|engine| {
            engine.load_track(
                0,
                AudioSource::File(FileAudioSource::new(
                    TrackId::new("no-bpm-exact.wav"),
                    short_tone_fixture(),
                    TrackMetadata::default(),
                )),
            )?;
            Ok(())
        })
        .expect("load");
    let mut evt = session.subscribe_evt_all("test").expect("sub");

    session
        .publish_cmd(Command::SetQuantize(SetQuantize {
            deck: 0,
            enabled: false,
        }))
        .expect("quantize off");
    let _ = recv_updated(&mut evt);

    session.publish_cmd(loop_in_cmd(123)).expect("loop in");
    let loop_in = recv_updated(&mut evt);
    assert_eq!(loop_in.pending_loop_in_ms, Some(123));
}

#[test]
fn loop_in_clamps_position_to_media_range() {
    let session = null_session_loaded();
    let mut evt = session.subscribe_evt_all("test").expect("sub");

    session
        .publish_cmd(Command::SetQuantize(SetQuantize {
            deck: 0,
            enabled: false,
        }))
        .expect("quantize off");
    let _ = recv_updated(&mut evt);

    session
        .publish_cmd(loop_in_cmd(1_000_000))
        .expect("loop in");
    let loop_in = recv_updated(&mut evt);
    let duration = loop_in.duration_ms.expect("duration");
    // Pin the fixture length instead of comparing two fields of the same event
    // (a bug that truncated both to the same wrong value would have passed).
    assert_eq!(duration, SHORT_TONE_LEN_MS, "fixture length");
    assert_eq!(
        loop_in.pending_loop_in_ms,
        Some(SHORT_TONE_LEN_MS),
        "loop-in past the media end clamps to the fixture end"
    );
}

#[test]
fn auto_loop_rejects_zero_and_non_finite_bpm_metadata() {
    for (id, bpm) in [("zero-bpm.wav", Some(0.0)), ("nan-bpm.wav", Some(f64::NAN))] {
        let config = EngineConfig {
            backend: "null".to_string(),
            ..Default::default()
        };
        let session = EngineSession::new(config).expect("session");
        session.with_engine(|engine| engine.start()).expect("start");
        session
            .with_engine(|engine| {
                engine.load_track(
                    0,
                    AudioSource::File(FileAudioSource::new(
                        TrackId::new(id),
                        short_tone_fixture(),
                        TrackMetadata {
                            bpm,
                            ..Default::default()
                        },
                    )),
                )?;
                Ok(())
            })
            .expect("load");
        let mut evt = session.subscribe_evt_all("test").expect("sub");

        session
            .publish_cmd(Command::SetAutoLoop(SetAutoLoop {
                deck: 0,
                beats: 4.0,
            }))
            .expect("auto loop");
        let error = recv_error(&mut evt);
        assert!(
            error
                .message
                .contains("Track BPM is required for auto loop"),
            "unexpected for {id}: {}",
            error.message
        );
    }
}

#[test]
fn unload_clears_duration() {
    let session = null_session_loaded();
    let mut evt = session.subscribe_evt_all("test").expect("sub");

    session
        .with_engine(|engine| {
            let epoch = engine.deck_load_epoch(0).expect("deck epoch");
            session.publish_cmd(Command::Unload(Unload { deck: 0, epoch }))
        })
        .expect("unload");
    let update = recv_updated(&mut evt);
    assert!(update.duration_ms.is_none());
    assert_eq!(
        update.cue_point_ms, None,
        "unload must clear the cue point along with the track"
    );
    assert!(update.active_loop.is_none());
    assert!(update.pending_loop_in_ms.is_none());
}

#[test]
fn delayed_unload_does_not_clear_a_newer_load_track() {
    let session = null_session_loaded();
    let mut evt = session.subscribe_evt_all("test").expect("sub");

    // Hold the engine lock across the enqueue and replacement so dispatch
    // cannot run until both tracks have committed.
    session
        .with_engine(|engine| {
            let epoch = engine.deck_load_epoch(0).expect("deck epoch");
            session.publish_cmd(Command::Unload(Unload { deck: 0, epoch }))?;
            engine.load_track(0, source_with_bpm("replacement.wav", 110.0))?;
            session.publish_cmd(Command::Play(Play { deck: 0 }))
        })
        .expect("queue unload and play around replacement");

    let update = recv_updated(&mut evt);
    assert!(update.playing);
    assert_eq!(update.track_id.as_deref(), Some("replacement.wav"));
}

/// Two decks at 120 BPM and phase 0, both loaded and ready to play.
fn two_deck_session() -> EngineSession {
    let config = EngineConfig {
        backend: "null".to_string(),
        ..Default::default()
    };
    let session = EngineSession::new(config).expect("session");
    session.with_engine(|engine| engine.start()).expect("start");
    session
        .with_engine(|engine| {
            engine.load_track(0, source_with_bpm("deck-a.wav", 120.0))?;
            engine.load_track(1, source_with_bpm("deck-b.wav", 120.0))?;
            Ok(())
        })
        .expect("load");
    session
}

/// Current media position of a deck, for tests that assert on a launch seek.
fn deck_position_ms(session: &EngineSession, deck_id: usize) -> i32 {
    session
        .with_engine(|engine| Ok(engine.deck_playback_ms(deck_id).expect("deck").0))
        .expect("engine")
}

#[test]
fn quantized_play_phase_matches_the_deck_already_playing() {
    let session = two_deck_session();
    session
        .with_engine(|engine| {
            // Deck A is 150 ms past its beat; deck B is 50 ms past its beat.
            engine.seek_deck(0, 150)?;
            engine.seek_deck(1, 50)?;
            Ok(())
        })
        .expect("seek");
    let mut evt = session.subscribe_evt_all("test").expect("sub");

    session
        .publish_cmd(Command::TogglePlay(TogglePlay { deck: 0 }))
        .expect("play deck A");
    let _ = recv_updated_where(&mut evt, |update| update.deck == 0);

    // Mixxx-style quantized launch: 120 BPM → +100 ms puts deck B 150 ms past
    // its beat, matching deck A.
    session
        .publish_cmd(Command::TogglePlay(TogglePlay { deck: 1 }))
        .expect("play deck B");
    let _ = recv_updated_where(&mut evt, |update| update.deck == 1);

    let position = deck_position_ms(&session, 1);
    assert!(
        (position - 150).abs() <= 2,
        "quantized launch should seek deck B to 150 ms, got {position}"
    );
}

#[test]
fn quantized_play_is_a_noop_when_no_other_deck_is_playing() {
    let session = two_deck_session();
    session
        .with_engine(|engine| {
            engine.seek_deck(1, 50)?;
            Ok(())
        })
        .expect("seek");
    let mut evt = session.subscribe_evt_all("test").expect("sub");

    session
        .publish_cmd(Command::TogglePlay(TogglePlay { deck: 1 }))
        .expect("play deck B");
    let _ = recv_updated_where(&mut evt, |update| update.deck == 1);

    let position = deck_position_ms(&session, 1);
    assert_eq!(
        position, 50,
        "no other deck plays, so the playhead stays put"
    );
}

#[test]
fn quantize_keeps_stored_loops_on_the_acting_decks_own_grid() {
    let session = two_deck_session();
    session
        .with_engine(|engine| {
            // Deck B plays on a 100 BPM grid with its first beat at 100 ms.
            let grid = grid_at(100, 100.0);
            assert_eq!(engine.apply_track_beat_grid("deck-b.wav", &grid), vec![1]);
            Ok(())
        })
        .expect("grid");
    let mut evt = session.subscribe_evt_all("test").expect("sub");

    session
        .publish_cmd(Command::TogglePlay(TogglePlay { deck: 1 }))
        .expect("play deck B");
    let _ = recv_updated_where(&mut evt, |update| update.deck == 1);

    // Loop In on deck A while deck B plays: deck A's own 120 BPM grid snaps
    // 150 ms to 0, not deck B's 100 BPM / 100 ms grid (which would give 100).
    session.publish_cmd(loop_in_cmd(150)).expect("loop in");
    let loop_in = recv_updated_where(&mut evt, |update| update.deck == 0);
    assert_eq!(loop_in.pending_loop_in_ms, Some(0));
}
