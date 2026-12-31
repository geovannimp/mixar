//! Integration: sync/master + speed follow on the cmd/evt bus.

#![allow(clippy::unwrap_used)] // test crate: unwrap on fixtures and helpers
mod common;

use bus_api::Command;
use bus_api::SetMasterDeck;
use bus_api::SetSpeed;
use bus_api::SetTempoRange;
use bus_api::SyncMode;
use bus_api::ToggleSync;
use common::recv_snapshot;
use common::recv_updated;
use common::recv_updated_where;
use common::source_with_bpm;
use engine_core::EngineConfig;
use engine_core::EngineSession;

fn null_session_with_synced_decks(master_bpm: f64, slave_bpm: f64) -> EngineSession {
    let config = EngineConfig {
        backend: "null".to_string(),
        ..Default::default()
    };
    let session = EngineSession::new(config).expect("session");
    session.with_engine(|engine| engine.start()).expect("start");
    session
        .with_engine(|engine| {
            engine.load_track(0, source_with_bpm("master.wav", master_bpm))?;
            engine.load_track(1, source_with_bpm("slave.wav", slave_bpm))?;
            Ok(())
        })
        .expect("load");
    session
}

#[test]
fn toggle_sync_publishes_tempo_mode_and_matched_speed() {
    let session = null_session_with_synced_decks(120.0, 100.0);
    let mut evt = session.subscribe_evt_all("test").expect("sub");

    session
        .publish_cmd(Command::ToggleSync(ToggleSync {
            deck: 1,
            beat_sync: false,
        }))
        .expect("toggle");

    let update = recv_updated(&mut evt);
    assert_eq!(update.deck, 1);
    assert_eq!(update.sync_mode, SyncMode::Tempo);
    // Master 120 BPM at unity → slave 100 BPM mirrors 120 BPM (1.2×). The
    // default ±6% fader cannot express that, so `speed` saturates; the actual
    // playback ratio must still track the master.
    assert!(
        (update.playback_ratio - 1.2).abs() < 1e-3,
        "slave should mirror the master tempo, ratio={}",
        update.playback_ratio
    );
}

#[test]
fn toggle_sync_prefers_double_tempo_when_closer() {
    let session = null_session_with_synced_decks(70.0, 130.0);
    let mut evt = session.subscribe_evt_all("test").expect("sub");

    session
        .publish_cmd(Command::SetMasterDeck(SetMasterDeck { deck: 0 }))
        .expect("master");
    let _ = recv_snapshot(&mut evt);

    session
        .publish_cmd(Command::ToggleSync(ToggleSync {
            deck: 1,
            beat_sync: false,
        }))
        .expect("toggle");

    let update = recv_updated_where(&mut evt, |update| update.deck == 1);
    // Master 70 BPM × 2 → slave 140 BPM (140/130 playback ratio), not 70 BPM.
    let expected = 140.0 / 130.0;
    assert!(
        (update.playback_ratio - expected).abs() < 1e-3,
        "slave should match double the master tempo, ratio={}",
        update.playback_ratio
    );
}

#[test]
fn beat_sync_aligns_phase_at_double_tempo() {
    // Master 60 BPM at 100 ms (0.1 beat), slave 100 BPM synced to 120 BPM
    // (1.2×): the slave's 600 ms media beat must be 0.2 into its beat → 120 ms.
    let session = null_session_with_synced_decks(60.0, 100.0);
    let slave_pos = session
        .with_engine(|engine| {
            engine.set_master_deck(0)?;
            engine.set_deck_quantize(1, false)?;
            engine.seek_deck(0, 100)?;
            engine.toggle_deck_sync(1, true)?;
            Ok(engine
                .deck_playback_ms(1)
                .ok_or_else(|| anyhow::anyhow!("missing deck 1"))?
                .0)
        })
        .expect("sync");
    assert!(
        (slave_pos - 120).abs() <= 1,
        "expected slave beat phase at 120 ms, got {slave_pos}"
    );
}

#[test]
fn master_speed_change_updates_synced_slave() {
    let session = null_session_with_synced_decks(120.0, 100.0);
    let mut evt = session.subscribe_evt_all("test").expect("sub");

    session
        .publish_cmd(Command::ToggleSync(ToggleSync {
            deck: 1,
            beat_sync: false,
        }))
        .expect("toggle");
    let _ = recv_updated(&mut evt);

    session
        .publish_cmd(Command::SetSpeed(SetSpeed {
            deck: 0,
            // Slower than unity: norm 0.8 with the default ±6% → ratio
            // 1 + (0.5 − 0.8)·0.12 = 0.964.
            speed: 0.8,
            soft_takeover: false,
        }))
        .expect("speed");

    // Master update first, then slave follow. Filter on the slave's deck id via
    // the shared helper so this wait reports timeouts/disconnects identically to
    // every other receive in the suite.
    let update = recv_updated_where(&mut evt, |update| update.deck == 1);
    // Slave target 0.964 × 120/100 = 1.1568, well outside the default ±6%
    // fader. Asserting the actual ratio means deleting `apply_tempo_sync`
    // fails this test even though the fader saturates.
    let ratio = update.playback_ratio;
    assert!(
        (ratio - 1.1568).abs() < 1e-3,
        "slave should follow the master's new tempo, slave_ratio={ratio}"
    );
}

#[test]
fn tempo_sync_stays_locked_across_tempo_range_changes() {
    let session = null_session_with_synced_decks(120.0, 100.0);
    let mut evt = session.subscribe_evt_all("test").expect("sub");

    session
        .publish_cmd(Command::ToggleSync(ToggleSync {
            deck: 1,
            beat_sync: false,
        }))
        .expect("toggle");
    let _ = recv_updated(&mut evt);

    // The slave's own fader span is display-only: it must not change the ratio
    // needed to mirror the master.
    for range in [0.06_f32, 0.10, 0.25] {
        session
            .publish_cmd(Command::SetTempoRange(SetTempoRange {
                deck: 1,
                tempo_range: range,
            }))
            .expect("range");
        let update = recv_updated_where(&mut evt, |update| update.deck == 1);
        assert!(
            (update.playback_ratio - 1.2).abs() < 1e-3,
            "range {range}: slave should still mirror the master, ratio={}",
            update.playback_ratio
        );
    }

    // The master's span does change its effective tempo; the slave follows it.
    session
        .publish_cmd(Command::SetSpeed(SetSpeed {
            deck: 0,
            speed: 0.0,
            soft_takeover: false,
        }))
        .expect("speed");
    let _ = recv_updated_where(&mut evt, |update| update.deck == 0);
    let slave = recv_updated_where(&mut evt, |update| update.deck == 1);
    assert!(
        (slave.playback_ratio - 1.272).abs() < 1e-3,
        "master at ±6% should give 1.06× → slave 1.272×, got {}",
        slave.playback_ratio
    );

    session
        .publish_cmd(Command::SetTempoRange(SetTempoRange {
            deck: 0,
            tempo_range: 0.10,
        }))
        .expect("range");
    let _ = recv_updated_where(&mut evt, |update| update.deck == 0);
    let slave = recv_updated_where(&mut evt, |update| update.deck == 1);
    assert!(
        (slave.playback_ratio - 1.32).abs() < 1e-3,
        "master at ±10% should give 1.10× → slave 1.32×, got {}",
        slave.playback_ratio
    );
}

#[test]
fn set_master_deck_publishes_status_with_master_deck() {
    let session = null_session_with_synced_decks(120.0, 100.0);
    let mut evt = session.subscribe_evt_all("test").expect("sub");

    session
        .publish_cmd(Command::SetMasterDeck(SetMasterDeck { deck: 1 }))
        .expect("master");

    let snapshot = recv_snapshot(&mut evt);
    assert_eq!(snapshot.status.master_deck, 1);
}
