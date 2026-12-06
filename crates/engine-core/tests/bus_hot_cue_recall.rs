//! Integration: trigger hot cue + recall saved loop on the bus.

#![allow(clippy::unwrap_used)] // test crate: unwrap on fixtures and helpers
mod common;

use bus_api::Command;
use bus_api::RecallSavedLoop;
use bus_api::TriggerHotCue;
use common::recv_updated;
use common::source_with_bpm;
use common::SHORT_TONE_LEN_MS;
use engine_core::EngineConfig;
use engine_core::EngineSession;

fn null_session_loaded() -> EngineSession {
    let config = EngineConfig {
        backend: "null".to_string(),
        ..Default::default()
    };
    let session = EngineSession::new(config).expect("session");
    session.with_engine(|engine| engine.start()).expect("start");
    session
        .with_engine(|engine| {
            engine.load_track(0, source_with_bpm("hotcue.wav", 120.0))?;
            Ok(())
        })
        .expect("load");
    session
}

#[test]
fn trigger_hot_cue_seeks_and_plays() {
    let session = null_session_loaded();
    let mut evt = session.subscribe_evt_all("test").expect("sub");

    session
        .publish_cmd(Command::TriggerHotCue(TriggerHotCue {
            deck: 0,
            position_ms: 500,
        }))
        .expect("trigger");

    let update = recv_updated(&mut evt);
    assert!(update.playing);
    let pos = update.position_ms.expect("position");
    assert!((pos - 500).abs() <= 1);
}

#[test]
fn recall_saved_loop_activates_without_playing() {
    let session = null_session_loaded();
    let mut evt = session.subscribe_evt_all("test").expect("sub");

    session
        .publish_cmd(Command::RecallSavedLoop(RecallSavedLoop {
            deck: 0,
            in_ms: 0,
            out_ms: 1000,
        }))
        .expect("recall");

    let update = recv_updated(&mut evt);
    assert!(!update.playing, "recall must not start playback");
    let region = update.active_loop.expect("loop");
    assert_eq!(region.in_ms, 0);
    assert_eq!(region.out_ms, 1000);
    assert!(region.active);
}

#[test]
fn recall_saved_loop_while_playing_keeps_playing() {
    let session = null_session_loaded();
    // Loop the 250 ms fixture before starting playback: an unlooped deck can
    // reach the end and publish `playing: false` under CI load, before the
    // recall update arrives, which flakes the assertion below.
    session
        .with_engine(|engine| engine.set_deck_loop_region(0, 0, SHORT_TONE_LEN_MS - 50))
        .expect("loop");
    session.with_engine(|engine| engine.play(0)).expect("play");
    let mut evt = session.subscribe_evt_all("test").expect("sub");

    session
        .publish_cmd(Command::RecallSavedLoop(RecallSavedLoop {
            deck: 0,
            in_ms: 0,
            out_ms: 1000,
        }))
        .expect("recall");

    let update = recv_updated(&mut evt);
    assert!(update.playing, "recall must not pause a playing deck");
    let region = update.active_loop.expect("loop");
    assert!(region.active);
}

#[test]
fn recall_saved_loop_keeps_position_before_out() {
    let session = null_session_loaded();
    session
        .with_engine(|engine| engine.seek_deck(0, 500))
        .expect("seek");
    let mut evt = session.subscribe_evt_all("test").expect("sub");

    session
        .publish_cmd(Command::RecallSavedLoop(RecallSavedLoop {
            deck: 0,
            in_ms: 0,
            out_ms: 1000,
        }))
        .expect("recall");

    let update = recv_updated(&mut evt);
    assert!(!update.playing, "recall must not start playback");
    let position = update.position_ms.expect("position");
    assert!((position - 500).abs() <= 1);
}

#[test]
fn recall_saved_loop_past_out_seeks_to_in() {
    let session = null_session_loaded();
    session
        .with_engine(|engine| engine.seek_deck(0, 1500))
        .expect("seek");
    let mut evt = session.subscribe_evt_all("test").expect("sub");

    session
        .publish_cmd(Command::RecallSavedLoop(RecallSavedLoop {
            deck: 0,
            in_ms: 0,
            out_ms: 1000,
        }))
        .expect("recall");

    let update = recv_updated(&mut evt);
    assert!(!update.playing, "recall must not start playback");
    let position = update.position_ms.expect("position");
    assert!(position.abs() <= 1);
}
