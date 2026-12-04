//! Convert SeaORM models to library-core types.

use std::path::PathBuf;

use library_core::{
    AudioSource, Collection, CollectionConfig, CollectionId, CollectionType, FileAudioSource,
    LibraryError, Result, StreamAudioSource, StreamProvider, TrackId, TrackMetadata,
};

use crate::entity::{collections, tracks};

fn non_zero_u16(value: i32) -> Option<u16> {
    u16::try_from(value).ok().filter(|v| *v > 0)
}

pub(crate) fn valid_energy_level(level: u8) -> Option<u8> {
    (1..=10).contains(&level).then_some(level)
}

pub fn track_metadata(model: &tracks::Model) -> TrackMetadata {
    TrackMetadata {
        title: model.title.clone(),
        artist: model.artist.clone(),
        album: model.album.clone(),
        genre: model.genre.clone(),
        bpm: model.bpm,
        key: model.key.clone(),
        duration_ms: model.duration_ms,
        sample_rate: model.sample_rate.map(|v| v as u32),
        channels: model.channels.map(|v| v as u16),
        bitrate_kbps: model.bitrate_kbps.map(|v| v as u32),
        replaygain_track_gain_db: model.replaygain_track_gain_db,
        isrc: model.isrc.clone(),
        // Columns are `INTEGER`; a value outside the model's width is treated
        // as absent rather than clamped into a plausible-looking wrong value.
        rating: model
            .rating
            .and_then(|v| u8::try_from(v).ok())
            .filter(|v| (1..=5).contains(v)),
        energy: model
            .energy
            .and_then(|v| u8::try_from(v).ok())
            .and_then(valid_energy_level),
        serato_play_count_baseline: model.serato_play_count_baseline,
        comment: model.comment.clone(),
        year: model.year.and_then(non_zero_u16),
        track_number: model.track_number.and_then(non_zero_u16),
        disc_number: model.disc_number.and_then(non_zero_u16),
        color_label: model.color_label.as_deref().and_then(|s| s.parse().ok()),
        color_rgb: model
            .color_rgb
            .and_then(|v| u32::try_from(v).ok())
            .filter(|v| *v <= 0x00FF_FFFF),
        loudness_lufs: model.loudness_lufs,
    }
}

pub fn track_source(model: tracks::Model) -> Result<AudioSource> {
    let metadata = track_metadata(&model);
    let id = TrackId::new(model.id);

    match model.source_type.as_str() {
        "file" => Ok(AudioSource::File(FileAudioSource::new(
            id,
            PathBuf::from(model.source_ref),
            metadata,
        ))),
        "stream" => {
            let provider_raw = model.provider.clone();
            let provider = provider_raw
                .as_deref()
                .map(|s| s.parse::<StreamProvider>())
                .transpose()
                .map_err(|_| LibraryError::Backend {
                    backend: "library",
                    message: format!("unknown stream provider: {provider_raw:?}"),
                })?;
            Ok(AudioSource::Stream(StreamAudioSource::new(
                id,
                model.source_ref,
                metadata,
                provider,
            )))
        }
        other => Err(LibraryError::Backend {
            backend: "library",
            message: format!("unknown source_type: {other}"),
        }),
    }
}

pub fn collection(model: collections::Model) -> Result<Collection> {
    let collection_type = model
        .collection_type
        .parse::<CollectionType>()
        .map_err(|_| LibraryError::Backend {
            backend: "library",
            message: format!("unknown collection_type: {}", model.collection_type),
        })?;

    let config = match collection_type {
        CollectionType::Folder => {
            let Some(fs_path) = model.fs_path else {
                return Err(LibraryError::Backend {
                    backend: "library",
                    message: "folder collection missing fs_path".into(),
                });
            };
            CollectionConfig::Folder {
                fs_path: PathBuf::from(fs_path),
                scan_folder_tree: model.scan_folder_tree != 0,
            }
        }
        CollectionType::Playlist => CollectionConfig::Playlist {
            sortable: model.sortable != 0,
        },
    };

    Ok(Collection {
        id: CollectionId::new(model.id),
        name: model.name,
        config,
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use sea_orm::{ActiveModelTrait, Set};

    /// Run `f` with the guard held, so its drop order stays inside one helper.
    fn with_conn<T>(db: &crate::db::Db, f: impl FnOnce(&sea_orm::DatabaseConnection) -> T) -> T {
        let conn = db.conn().unwrap();
        f(conn.as_connection())
    }

    #[test]
    fn track_metadata_maps_only_valid_raw_colours() {
        let db = crate::db::open_in_memory().unwrap();

        with_conn(&db, |conn| {
            for (id, stored, expected) in [
                ("valid", 0x12_3456i64, Some(0x12_3456u32)),
                ("white", 0x00FF_FFFF, Some(0x00FF_FFFF)),
                ("black", 0, Some(0)),
                ("absent", -1, None),
                ("too-big", 16_777_216, None),
                ("negative", -16, None),
            ] {
                let row = tracks::ActiveModel {
                    id: Set(id.into()),
                    source_type: Set(library_core::SOURCE_TYPE_FILE.into()),
                    source_ref: Set(format!("/music/{id}.wav")),
                    // `absent` is written as NULL below, not as -1.
                    color_rgb: Set((id != "absent").then_some(stored as i32)),
                    added_at: Set("now".into()),
                    updated_at: Set("now".into()),
                    ..Default::default()
                }
                .insert(conn)
                .unwrap();
                assert_eq!(track_metadata(&row).color_rgb, expected, "{id}");
            }
        });
    }

    #[test]
    fn track_metadata_normalizes_user_owned_columns() {
        let db = crate::db::open_in_memory().unwrap();

        with_conn(&db, |conn| {
            let invalid = tracks::ActiveModel {
                id: Set("bad".into()),
                source_type: Set(library_core::SOURCE_TYPE_FILE.into()),
                source_ref: Set("/music/bad.wav".into()),
                rating: Set(Some(9)),
                year: Set(Some(0)),
                track_number: Set(Some(-1)),
                disc_number: Set(Some(70_000)),
                color_label: Set(Some("mauve".into())),
                added_at: Set("now".into()),
                updated_at: Set("now".into()),
                ..Default::default()
            }
            .insert(conn)
            .unwrap();
            let metadata = track_metadata(&invalid);
            assert_eq!(metadata.rating, None);
            assert_eq!(metadata.year, None);
            assert_eq!(metadata.track_number, None);
            assert_eq!(metadata.disc_number, None);
            assert_eq!(metadata.color_label, None);

            let valid = tracks::ActiveModel {
                id: Set("good".into()),
                source_type: Set(library_core::SOURCE_TYPE_FILE.into()),
                source_ref: Set("/music/good.wav".into()),
                rating: Set(Some(4)),
                year: Set(Some(2024)),
                track_number: Set(Some(3)),
                disc_number: Set(Some(2)),
                color_label: Set(Some("Aqua".into())),
                added_at: Set("now".into()),
                updated_at: Set("now".into()),
                ..Default::default()
            }
            .insert(conn)
            .unwrap();
            let metadata = track_metadata(&valid);
            assert_eq!(metadata.rating, Some(4));
            assert_eq!(metadata.year, Some(2024));
            assert_eq!(metadata.track_number, Some(3));
            assert_eq!(metadata.disc_number, Some(2));
            assert_eq!(metadata.color_label, Some(library_core::ColorLabel::Aqua));
        });
    }
}
