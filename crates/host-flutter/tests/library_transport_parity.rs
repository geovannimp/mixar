//! LibraryTransport parity: add folder, resolve paths, artwork metadata, bus cmds.

#![allow(clippy::unwrap_used)] // test crate: unwrap on fixtures and helpers
use std::io::Write;
use std::path::Path;
use std::time::Duration;

use bus_api::Error;
use bus_api::Event;
use bus_api::TrackUpdated;
use host_flutter::api::library::SamplerPlayMode;
use library_core::WritableLibrary;
use lofty::config::WriteOptions;
use lofty::picture::{MimeType, Picture, PictureType};
use lofty::prelude::*;
use lofty::probe::Probe;
use lofty::tag::{Tag, TagType};

#[test]
fn create_sampler_bank_trims_names_and_maps_play_modes() {
    let transport = host_flutter::testing::open_library_in_memory().unwrap();

    let err = transport
        .create_sampler_bank("   ".into(), None)
        .unwrap_err();
    assert!(err.contains("empty"), "unexpected error: {err}");

    let bank = transport
        .create_sampler_bank("  Pads  ".into(), Some(SamplerPlayMode::Hold))
        .unwrap();
    assert_eq!(bank.name, "Pads");
    assert_eq!(bank.play_mode, Some(SamplerPlayMode::Hold));

    let banks = transport.list_sampler_banks().unwrap();
    assert_eq!(banks.len(), 1);
    assert_eq!(banks[0].id, bank.id);
}

/// Seeds a library file with one imported track at `baseline` plus one
/// committed history play, then returns the track id.
fn seed_library_with_play(db_path: &Path, baseline: i64) -> String {
    let mut lib =
        library::LibraryManager::open(db_path, library::LibraryConfig::default()).expect("library");
    lib.set_buses(library::LibraryBuses::new());
    lib.set_history_settings(library::HistorySettings {
        enabled: true,
        session_idle_minutes: 60,
        min_play_seconds: 0,
        min_deck_volume: 0.2,
    });
    let metadata = library_core::TrackMetadata::default();
    let track_path = db_path.with_file_name("tagged.wav");
    write_tagged_wav(&track_path, baseline);
    let track_id = lib
        .import_track(&track_path, &metadata)
        .expect("import")
        .source
        .id()
        .as_str()
        .to_string();
    let track_path = track_path.to_string_lossy().into_owned();
    lib.history_on_deck_updated(
        0,
        library::DeckPlaySnapshot {
            playing: true,
            volume: 1.0,
            crossfader_assign: audio_core::CrossfaderAssign::A,
            track_id: Some(track_id.clone()),
            track_path: Some(track_path),
            title: None,
            artist: None,
            album: None,
            bpm: None,
            key: None,
            isrc: None,
            duration_ms: None,
        },
    )
    .expect("deck playing");
    lib.history_tick().expect("commit play");
    track_id
}

#[test]
fn track_play_count_derives_the_total_and_rejects_unknown_ids() {
    let dir = tempfile::tempdir().unwrap();
    let db_path = dir.path().join("library.db");
    let track_id = seed_library_with_play(&db_path, 12);

    let transport = host_flutter::testing::open_library_at(&db_path).unwrap();
    assert_eq!(
        transport.track_play_count(track_id.clone()).unwrap(),
        13,
        "baseline 12 plus one committed play"
    );
    let err = transport.track_play_count("missing".into()).unwrap_err();
    assert!(err.contains("missing"), "unexpected error: {err}");
}

fn write_minimal_wav(path: &Path) {
    let sample_rate = 8_000u32;
    let sample_count = sample_rate as usize; // 1s mono
    let pcm = vec![0u8; sample_count * 2];
    let data_size = pcm.len() as u32;
    let file_size = 36 + data_size;
    let mut file = std::fs::File::create(path).unwrap();
    file.write_all(b"RIFF").unwrap();
    file.write_all(&file_size.to_le_bytes()).unwrap();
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

fn syncsafe_len(len: usize) -> [u8; 4] {
    [
        ((len >> 21) & 0x7F) as u8,
        ((len >> 14) & 0x7F) as u8,
        ((len >> 7) & 0x7F) as u8,
        (len & 0x7F) as u8,
    ]
}

fn push_riff_chunk(out: &mut Vec<u8>, id: &[u8; 4], data: &[u8]) {
    out.extend_from_slice(id);
    out.extend_from_slice(&(data.len() as u32).to_le_bytes());
    out.extend_from_slice(data);
    if data.len() % 2 == 1 {
        out.push(0);
    }
}

/// A WAV whose ID3 chunk carries `TXXX SERATO_PLAYCOUNT`, like Serato writes.
fn write_tagged_wav(path: &Path, play_count: i64) {
    let sample_rate = 8_000u32;
    let pcm = vec![0u8; sample_rate as usize * 2];
    let mut fmt = Vec::new();
    fmt.extend_from_slice(&1u16.to_le_bytes());
    fmt.extend_from_slice(&1u16.to_le_bytes());
    fmt.extend_from_slice(&sample_rate.to_le_bytes());
    fmt.extend_from_slice(&(sample_rate * 2).to_le_bytes());
    fmt.extend_from_slice(&2u16.to_le_bytes());
    fmt.extend_from_slice(&16u16.to_le_bytes());

    let mut frame_data = vec![0u8];
    frame_data.extend_from_slice(b"SERATO_PLAYCOUNT");
    frame_data.push(0);
    frame_data.extend_from_slice(play_count.to_string().as_bytes());

    let mut frame = Vec::new();
    frame.extend_from_slice(b"TXXX");
    frame.extend_from_slice(&syncsafe_len(frame_data.len()));
    frame.extend_from_slice(&[0, 0]);
    frame.extend_from_slice(&frame_data);

    let mut id3 = Vec::new();
    id3.extend_from_slice(b"ID3");
    id3.extend_from_slice(&[4, 0, 0]);
    id3.extend_from_slice(&syncsafe_len(frame.len()));
    id3.extend_from_slice(&frame);

    let mut chunks = Vec::new();
    push_riff_chunk(&mut chunks, b"fmt ", &fmt);
    push_riff_chunk(&mut chunks, b"data", &pcm);
    push_riff_chunk(&mut chunks, b"id3 ", &id3);

    let mut out = Vec::new();
    out.extend_from_slice(b"RIFF");
    out.extend_from_slice(&((chunks.len() + 4) as u32).to_le_bytes());
    out.extend_from_slice(b"WAVE");
    out.extend_from_slice(&chunks);
    std::fs::write(path, out).unwrap();
}

fn write_wav_with_artwork(path: &Path, artwork: &[u8]) {
    write_minimal_wav(path);
    let mut tagged = Probe::open(path).unwrap().read().unwrap();
    if tagged.primary_tag().is_none() {
        tagged.insert_tag(Tag::new(TagType::Id3v2));
    }
    let tag = tagged.primary_tag_mut().expect("id3 tag");
    tag.set_picture(
        0,
        Picture::unchecked(artwork.to_vec())
            .pic_type(PictureType::CoverFront)
            .mime_type(MimeType::Png)
            .build(),
    );
    tagged
        .save_to_path(path, WriteOptions::default())
        .expect("save artwork tag");

    // Fail loudly when the container dropped the picture: a silently
    // unsupported container must not read as "this track has no artwork".
    let reread = Probe::open(path).unwrap().read().unwrap();
    assert_eq!(
        reread.primary_tag().expect("id3 tag").pictures().len(),
        1,
        "lofty must read back the picture it wrote"
    );
}

/// 300×200 PNG cover — larger than the UI thumbnail edge, so it gets resized.
fn cover_png() -> Vec<u8> {
    let rgb = image::RgbImage::from_fn(300, 200, |x, y| {
        image::Rgb([(x % 256) as u8, (y % 256) as u8, 32])
    });
    let mut bytes = Vec::new();
    image::DynamicImage::ImageRgb8(rgb)
        .write_to(
            &mut std::io::Cursor::new(&mut bytes),
            image::ImageFormat::Png,
        )
        .expect("encode cover");
    bytes
}

#[test]
fn add_folder_resolve_and_track_artwork_metadata() {
    let dir = tempfile::tempdir().unwrap();
    let bare = dir.path().join("track_a.wav");
    write_minimal_wav(&bare);
    let cover = cover_png();
    let with_art = dir.path().join("track_cover.wav");
    write_wav_with_artwork(&with_art, &cover);

    let transport = host_flutter::testing::open_library_in_memory().unwrap();
    let added = transport
        .add_folder_collection(dir.path().to_string_lossy().into_owned(), true, None)
        .unwrap();
    assert_eq!(added.added, 2);
    assert_eq!(added.collection.track_count, 2);

    let collections = transport.list_collections().unwrap();
    assert_eq!(collections.len(), 1);
    assert_eq!(collections[0].track_count, 2);

    let tracks = transport
        .list_collection_entries(collections[0].id.clone())
        .unwrap();
    assert_eq!(tracks.len(), 2);

    let bare_row = tracks
        .iter()
        .find(|t| t.path.ends_with("track_a.wav"))
        .expect("bare wav");
    assert!(bare_row.artwork.is_none());

    let cover_row = tracks
        .iter()
        .find(|t| t.path.ends_with("track_cover.wav"))
        .expect("cover wav");
    // Lists stay artwork-free until covers are stored in library.db.
    assert!(cover_row.artwork.is_none());

    let resolved = transport
        .resolve_tracks_for_paths(vec![bare.to_string_lossy().into_owned()])
        .unwrap();
    assert_eq!(resolved.len(), 1);
    assert_eq!(resolved[0].track.id, bare_row.id);

    // Artwork comes back as a UI thumbnail, never as the full-resolution cover.
    let fetched = transport.get_track(cover_row.id.clone()).unwrap().unwrap();
    let artwork = fetched.artwork.expect("cover artwork");
    assert_ne!(artwork, cover, "the full-size cover must not be shipped");
    let decoded = image::load_from_memory(&artwork).expect("artwork is an image");
    assert!(decoded.width().max(decoded.height()) <= library::ARTWORK_UI_EDGE_PX);
}

#[test]
fn delete_collection_removes_orphaned_tracks() {
    let dir = tempfile::tempdir().unwrap();
    write_minimal_wav(&dir.path().join("keep.wav"));

    let transport = host_flutter::testing::open_library_in_memory().unwrap();
    let added = transport
        .add_folder_collection(dir.path().to_string_lossy().into_owned(), true, None)
        .unwrap();
    let collection_id = added.collection.id.clone();
    let track_id = transport
        .list_collection_entries(collection_id.clone())
        .unwrap()[0]
        .id
        .clone();

    transport.delete_collection(collection_id.clone()).unwrap();

    assert!(transport.list_collections().unwrap().is_empty());
    assert!(
        transport.get_track(track_id).unwrap().is_none(),
        "the collection was the only reference to the track"
    );
    assert!(
        transport.delete_collection(collection_id).is_err(),
        "second delete reports the missing collection"
    );
}

#[test]
fn add_folder_collection_skips_nested_when_not_recursive() {
    let dir = tempfile::tempdir().unwrap();
    write_minimal_wav(&dir.path().join("root.wav"));
    let nested = dir.path().join("nested");
    std::fs::create_dir(&nested).unwrap();
    write_minimal_wav(&nested.join("child.wav"));

    let shallow = host_flutter::testing::open_library_in_memory().unwrap();
    let added = shallow
        .add_folder_collection(dir.path().to_string_lossy().into_owned(), false, None)
        .unwrap();
    assert_eq!(added.added, 1);

    let deep = host_flutter::testing::open_library_in_memory().unwrap();
    let added = deep
        .add_folder_collection(dir.path().to_string_lossy().into_owned(), true, None)
        .unwrap();
    assert_eq!(added.added, 2);
}

#[test]
fn refresh_missing_track_publishes_error_evt() {
    let transport = host_flutter::testing::open_library_in_memory().unwrap();
    let mut rx = transport.bus().subscribe_evt("test").unwrap();

    transport.refresh_track("missing-track-id".into()).unwrap();

    let event = rx
        .recv_timeout(Duration::from_secs(2))
        .expect("evt bus alive")
        .expect("Error evt");
    match event.as_ref() {
        Event::Error(Error {
            message, track_id, ..
        }) => {
            assert!(!message.is_empty());
            assert_eq!(track_id.as_deref(), Some("missing-track-id"));
        }
        other => panic!("unexpected event {other:?}"),
    }
}

#[test]
fn analyze_missing_track_publishes_error_evt() {
    let transport = host_flutter::testing::open_library_in_memory().unwrap();
    let mut rx = transport.bus().subscribe_evt("test").unwrap();

    transport
        .analyze_track("missing-track-id".into(), false)
        .unwrap();

    let deadline = std::time::Instant::now() + Duration::from_secs(2);
    let event = loop {
        let remaining = deadline.saturating_duration_since(std::time::Instant::now());
        let event = rx
            .recv_timeout(remaining)
            .expect("evt bus alive")
            .expect("Error evt");
        // Analyze publishes TrackProgress before failure; wait for the Error.
        match event.as_ref() {
            Event::Error(_) => break event,
            Event::TrackProgress(_) => {}
            other => panic!("unexpected event before Error: {other:?}"),
        }
    };
    match event.as_ref() {
        Event::Error(Error {
            message, track_id, ..
        }) => {
            assert!(!message.is_empty());
            assert_eq!(track_id.as_deref(), Some("missing-track-id"));
        }
        other => panic!("unexpected event {other:?}"),
    }
}

#[test]
fn refresh_existing_track_emits_track_updated() {
    let dir = tempfile::tempdir().unwrap();
    let wav = dir.path().join("track_b.wav");
    write_minimal_wav(&wav);

    let transport = host_flutter::testing::open_library_in_memory().unwrap();
    let added = transport
        .add_folder_collection(dir.path().to_string_lossy().into_owned(), true, None)
        .unwrap();
    let tracks = transport
        .list_collection_entries(added.collection.id.clone())
        .unwrap();
    assert_eq!(tracks.len(), 1);

    let mut rx = transport.bus().subscribe_evt("test").unwrap();
    transport.refresh_track(tracks[0].id.clone()).unwrap();

    let event = rx
        .recv_timeout(Duration::from_secs(2))
        .expect("evt bus alive")
        .expect("TrackUpdated evt");
    match event.as_ref() {
        Event::TrackUpdated(TrackUpdated { track }) => {
            assert_eq!(track.id, tracks[0].id);
            assert!(track.path.ends_with("track_b.wav"));
        }
        other => panic!("unexpected event {other:?}"),
    }
}

/// A library save is visible to every observer, and the engine applies the ack.
///
/// The engine only commits deck memory when the library confirms with
/// `HotCuesChanged`; that acknowledgement now travels on a topic-filtered
/// subscription, so this covers the filter as well as the event itself.
#[test]
fn saving_a_hot_cue_reaches_every_observer_and_the_engine() {
    let dir = tempfile::tempdir().unwrap();
    let wav = dir.path().join("track_cue.wav");
    write_minimal_wav(&wav);

    let bus = host_flutter::api::bus::BusTransport::open().unwrap();
    let library = host_flutter::api::library::LibraryTransport::open_in_memory(&bus).unwrap();
    let added = library
        .add_folder_collection(dir.path().to_string_lossy().into_owned(), true, None)
        .unwrap();
    let tracks = library
        .list_collection_entries(added.collection.id.clone())
        .unwrap();
    assert_eq!(tracks.len(), 1);
    let track_id = tracks[0].id.clone();

    let config = engine_core::EngineConfig {
        backend: "null".into(),
        ..engine_core::EngineConfig::default()
    };
    let engine = host_flutter::testing::start_engine(&bus, &library, config).unwrap();

    // Two observers, both registered before the save: the Flutter stream and a
    // history-shaped observer with its own label.
    let mut flutter = host_flutter::testing::subscribe_evt(&bus).unwrap();
    let mut history = host_flutter::testing::subscribe_evt(&bus).unwrap();

    engine
        .load_path(0, wav.to_string_lossy().into_owned())
        .unwrap();
    // Drain the load burst so the assertions below see the save's events.
    let deadline = std::time::Instant::now() + Duration::from_secs(5);
    while std::time::Instant::now() < deadline {
        match flutter.recv_timeout(Duration::from_millis(50)) {
            Ok(Some(event)) => {
                if matches!(event.as_ref(), Event::DeckUpdated(update) if update.deck == 0) {
                    break;
                }
            }
            Ok(None) => {}
            Err(error) => panic!("evt bus disconnected: {error}"),
        }
    }

    engine.set_cue_point(0).unwrap();
    engine.hot_cue_pad_press(0, 1, false).unwrap();

    // Each observer scans its own stream: both receive the whole sequence, so
    // the same acknowledgement must appear in both, in order.
    let mut flutter_hot_cues = None;
    let mut acknowledged_on_deck = false;
    let deadline = std::time::Instant::now() + Duration::from_secs(5);
    while std::time::Instant::now() < deadline {
        let Ok(Some(event)) = flutter.recv_timeout(Duration::from_millis(50)) else {
            continue;
        };
        match event.as_ref() {
            Event::HotCuesChanged(changed) => {
                assert_eq!(changed.track_id, track_id, "the save names its track");
                flutter_hot_cues = Some(changed.hot_cues.clone());
            }
            Event::DeckUpdated(update) if update.deck == 0 && !update.hot_cues.is_empty() => {
                acknowledged_on_deck = true;
            }
            _ => {}
        }
        if flutter_hot_cues.is_some() && acknowledged_on_deck {
            break;
        }
    }

    let mut history_hot_cues = None;
    let deadline = std::time::Instant::now() + Duration::from_secs(5);
    while std::time::Instant::now() < deadline && history_hot_cues.is_none() {
        let Ok(Some(event)) = history.recv_timeout(Duration::from_millis(50)) else {
            continue;
        };
        if let Event::HotCuesChanged(changed) = event.as_ref() {
            history_hot_cues = Some(changed.hot_cues.clone());
        }
    }
    assert_eq!(
        history_hot_cues, flutter_hot_cues,
        "every observer sees the same acknowledgement"
    );

    assert!(
        flutter_hot_cues.is_some(),
        "the library save published no HotCuesChanged"
    );
    assert!(
        acknowledged_on_deck,
        "the engine never committed the acknowledged hot cue"
    );
}
