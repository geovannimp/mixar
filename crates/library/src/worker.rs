//! Library worker thread: drains cmd bus and publishes evt.

use crate::bus::LibraryBuses;
use crate::{HotCueRecord, LibraryError, LibraryManager, LoopRecord};
use bus_api::AnalyzeTrack;
use bus_api::BeatGrid;
use bus_api::BeatGridChanged;
use bus_api::BeatSegment;
use bus_api::Command;
use bus_api::DeleteTrackHotCue;
use bus_api::DeleteTrackLoop;
use bus_api::Error;
use bus_api::Event;
use bus_api::GenerateStems;
use bus_api::HotCue;
use bus_api::HotCuesChanged;
use bus_api::LoopsChanged;
use bus_api::RefreshTrack;
use bus_api::SaveBeatGrid;
use bus_api::SaveTrackCue;
use bus_api::SaveTrackHotCue;
use bus_api::SaveTrackLoop;
use bus_api::SavedLoop;
use bus_api::TrackAnalyzed;
use bus_api::TrackProgress;
use bus_api::TrackSummary;
use bus_api::TrackUpdated;
use bus_api::AUTO_LOOP_SLOT;
use library_core::{AnalyzeTrackOptions, AudioSource, Library, TrackId};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};
use std::thread::{self, JoinHandle};
use std::time::Duration;

/// How long each worker blocks (on its cmd bus or its stem queue) before
/// re-checking the shutdown flag.
///
/// This bounds how long `Drop` waits to join an idle worker, and every
/// `LibraryTransport` drop pays it (15+ per `host-flutter` test run), so it is
/// kept short. The timeout is a no-op poll in both loops, which differ in how it
/// is reported: the cmd loop's subscriber returns `Ok(None)`, the stem loop's
/// `std::sync::mpsc` receiver returns `Err(RecvTimeoutError::Timeout)`.
const RECV_TIMEOUT: Duration = Duration::from_millis(25);

/// Host-owned library cmd worker (JoinHandle must not live inside `Mutex<LibraryManager>`).
pub struct LibraryWorker {
    shutdown: Arc<AtomicBool>,
    handle: Option<JoinHandle<()>>,
    stem_handle: Option<JoinHandle<()>>,
}

impl Drop for LibraryWorker {
    fn drop(&mut self) {
        self.shutdown.store(true, Ordering::Relaxed);
        if let Some(handle) = self.handle.take() {
            let _ = handle.join();
        }
        // Join the serial stem thread too so a mid-shutdown Demucs pass finishes
        // writing its cache instead of leaving a partial file. No active job in
        // the common case means this returns immediately.
        if let Some(handle) = self.stem_handle.take() {
            let _ = handle.join();
        }
    }
}

/// Spawn the cmd-draining worker using buses attached to `library`.
///
/// Errors if [`LibraryManager::set_buses`] was not called, or if the worker
/// fails to subscribe to the cmd bus.
pub fn spawn_library_worker(library: Arc<Mutex<LibraryManager>>) -> crate::Result<LibraryWorker> {
    let buses = attach_buses(&library)?;

    let shutdown = Arc::new(AtomicBool::new(false));
    let library_handle = Arc::clone(&library);
    let shutdown_flag = Arc::clone(&shutdown);
    let (ready_tx, ready_rx) = std::sync::mpsc::channel::<std::result::Result<(), String>>();
    let handle = thread::spawn(move || {
        worker_thread_loop(buses, library_handle, shutdown_flag, ready_tx);
    });
    ready_rx
        .recv()
        .map_err(|_| LibraryError::Io(std::io::Error::other("library worker failed to start")))?
        .map_err(|e| LibraryError::Io(std::io::Error::other(e)))?;

    // Serial stem-job thread: one Demucs/ONNX pass at a time. Bulk stem queues
    // (collection-wide "generate stems") would otherwise spawn one thread per
    // cmd and OOM.
    let (stem_tx, stem_rx) = std::sync::mpsc::channel::<String>();
    attach_buses(&library)?.set_stem_queue(stem_tx);
    let stem_library = Arc::clone(&library);
    let stem_buses = attach_buses(&library)?;
    let stem_shutdown = Arc::clone(&shutdown);
    let stem_handle = thread::Builder::new()
        .name("library-stems".into())
        .spawn(move || stem_thread_loop(stem_rx, stem_library, stem_buses, stem_shutdown))
        .map_err(|e| LibraryError::Io(std::io::Error::other(e.to_string())))?;

    Ok(LibraryWorker {
        shutdown,
        handle: Some(handle),
        stem_handle: Some(stem_handle),
    })
}

/// Clone the buses attached to `library`, or explain why there are none.
fn attach_buses(library: &Arc<Mutex<LibraryManager>>) -> crate::Result<LibraryBuses> {
    let lib = library.lock().unwrap_or_else(|e| e.into_inner());
    lib.buses().ok_or_else(|| LibraryError::Backend {
        backend: "library",
        message: "library buses not attached; call set_buses before spawn_library_worker".into(),
    })
}

pub(crate) fn worker_thread_loop(
    buses: LibraryBuses,
    library: Arc<Mutex<LibraryManager>>,
    shutdown: Arc<AtomicBool>,
    ready: std::sync::mpsc::Sender<Result<(), String>>,
) {
    let mut cmd = match buses.subscribe_cmd() {
        Ok(cmd) => cmd,
        Err(e) => {
            let _ = ready.send(Err(e.to_string()));
            return;
        }
    };
    let _ = ready.send(Ok(()));

    while !shutdown.load(Ordering::Relaxed) {
        match cmd.recv_timeout(RECV_TIMEOUT) {
            Ok(Some(command)) => handle_cmd(command, &library, &buses),
            Ok(None) => continue,
            Err(_) => break,
        }
    }
}

fn handle_cmd(command: Command, library: &Arc<Mutex<LibraryManager>>, buses: &LibraryBuses) {
    match command {
        Command::AnalyzeTrack(cmd) => handle_analyze(cmd, library, buses),
        Command::GenerateStems(cmd) => handle_generate_stems(cmd, library, buses),
        Command::RefreshTrack(cmd) => handle_refresh_track(cmd, library, buses),
        Command::SaveTrackHotCue(cmd) => handle_save_hot_cue(cmd, library, buses),
        Command::DeleteTrackHotCue(cmd) => handle_delete_hot_cue(cmd, library, buses),
        Command::SaveTrackLoop(cmd) => handle_save_loop(cmd, library, buses),
        Command::DeleteTrackLoop(cmd) => handle_delete_loop(cmd, library, buses),
        Command::SaveBeatGrid(cmd) => handle_save_beat_grid(cmd, library, buses),
        Command::SaveTrackCue(cmd) => handle_save_track_cue(cmd, library, buses),
        // Every engine-owned command. Routing sends a command only to its
        // target's single inbox, so this worker never receives one; the arms
        // exist so a new variant has to be classified by both dispatchers
        // instead of falling into a catch-all.
        Command::Play(_)
        | Command::Pause(_)
        | Command::TogglePlay(_)
        | Command::Seek(_)
        | Command::Unload(_)
        | Command::SetVolume(_)
        | Command::SetEq(_)
        | Command::SetEqBand(_)
        | Command::SetStemEqBand(_)
        | Command::SetStemEqEnabled(_)
        | Command::ToggleStemEq(_)
        | Command::SetFilter(_)
        | Command::SetGainTrim(_)
        | Command::SetHeadphoneCue(_)
        | Command::ToggleHeadphoneCue(_)
        | Command::SetCrossfaderAssign(_)
        | Command::SetSpeed(_)
        | Command::SetTempoRange(_)
        | Command::SetTempoCurve(_)
        | Command::SetKeyLock(_)
        | Command::SetKeyShift(_)
        | Command::SetKeyboardRoot(_)
        | Command::SetKeyboardPage(_)
        | Command::SetKeyShiftPage(_)
        | Command::ToggleSync(_)
        | Command::SetMasterDeck(_)
        | Command::SetCuePoint(_)
        | Command::BeginCueHold(_)
        | Command::EndCueHold(_)
        | Command::FaderStart(_)
        | Command::FaderStop(_)
        | Command::SetFaderStartNative(_)
        | Command::SetQuantize(_)
        | Command::ToggleQuantize(_)
        | Command::SetSlip(_)
        | Command::ToggleSlip(_)
        | Command::SetAutoLoop(_)
        | Command::LoopIn(_)
        | Command::LoopOut(_)
        | Command::ExitLoop(_)
        | Command::RecallSavedLoop(_)
        | Command::BeginLoopRoll(_)
        | Command::EndLoopRoll(_)
        | Command::BeatJump(_)
        | Command::SetPadMode(_)
        | Command::PadPress(_)
        | Command::PadRelease(_)
        | Command::HotCuePadPress(_)
        | Command::HotCuePadRelease(_)
        | Command::LoopRollPadPress(_)
        | Command::LoopRollPadRelease(_)
        | Command::BeatJumpPadPress(_)
        | Command::BeatJumpPadRelease(_)
        | Command::SamplerPadPress(_)
        | Command::SamplerPadRelease(_)
        | Command::KeyboardPadPress(_)
        | Command::KeyboardPadRelease(_)
        | Command::KeyShiftPadPress(_)
        | Command::KeyShiftPadRelease(_)
        | Command::TriggerHotCue(_)
        | Command::SaveDeckHotCue(_)
        | Command::DeleteDeckHotCue(_)
        | Command::AssignSampler(_)
        | Command::AssignSamplerTrack(_)
        | Command::ClearSampler(_)
        | Command::JogTouch(_)
        | Command::JogTurn(_)
        | Command::SetJogMode(_)
        | Command::SetCrossfader(_)
        | Command::SetMasterVolume(_)
        | Command::SetCueVolume(_)
        | Command::SetCueMix(_)
        | Command::SetMasterCue(_)
        | Command::ToggleMasterCue(_)
        | Command::SetCurveLibrary(_)
        | Command::SetCrossfaderCurve(_)
        | Command::SetCrossfaderCurveAmount(_)
        | Command::SetCrossfaderBehavior(_)
        | Command::SetChannelFaderCurve(_)
        | Command::SetFxUnitSlot(_)
        | Command::SetFxUnitSlotEnabled(_)
        | Command::SetFxUnitWet(_)
        | Command::SetFxLevelCurve(_)
        | Command::SetFxUnitParam(_)
        | Command::SetDeckFxRouted(_) => {}
    }
}

fn handle_refresh_track(
    cmd: RefreshTrack,
    library: &Arc<Mutex<LibraryManager>>,
    buses: &LibraryBuses,
) {
    let track_id = cmd.track_id;
    let id = TrackId::new(track_id.clone());
    let result = {
        let lib = library.lock().unwrap_or_else(|e| e.into_inner());
        match lib.get_track(&id) {
            // Cues and loops are library rows for any source, so a stream
            // republishes them too; only the metadata refresh needs a file.
            Ok(Some(source)) => Ok((
                track_summary(&source),
                lib.list_track_hot_cues(&id),
                lib.list_track_loops(&id),
            )),
            Ok(None) => Err(format!("Track not found: {track_id}")),
            Err(err) => Err(err.to_string()),
        }
    };

    match result {
        Ok((track, cues, loops)) => {
            if let Some(track) = track {
                publish_evt(buses, Event::TrackUpdated(TrackUpdated { track }));
            }
            match cues {
                Ok(rows) => {
                    publish_evt(
                        buses,
                        Event::HotCuesChanged(HotCuesChanged {
                            track_id: track_id.clone(),
                            hot_cues: rows.into_iter().map(hot_cue_from_record).collect(),
                        }),
                    );
                }
                Err(err) => publish_error(buses, err.to_string(), Some(track_id.clone())),
            }
            match loops {
                Ok(rows) => {
                    publish_evt(
                        buses,
                        Event::LoopsChanged(LoopsChanged {
                            track_id: track_id.clone(),
                            loops: rows.into_iter().map(saved_loop_from_record).collect(),
                        }),
                    );
                }
                Err(err) => publish_error(buses, err.to_string(), Some(track_id)),
            }
        }
        Err(message) => publish_error(buses, message, Some(track_id)),
    }
}

fn handle_analyze(cmd: AnalyzeTrack, library: &Arc<Mutex<LibraryManager>>, buses: &LibraryBuses) {
    let AnalyzeTrack { track_id, force } = cmd;
    let duration = *buses
        .analysis_duration_arc()
        .lock()
        .unwrap_or_else(|e| e.into_inner());
    let cue_threshold_db = buses.cue_threshold_db();

    let options = AnalyzeTrackOptions {
        force,
        analysis_duration: duration,
        cue_threshold_db: Some(cue_threshold_db),
    };

    publish_evt(
        buses,
        Event::TrackProgress(TrackProgress {
            track_id: track_id.clone(),
            phase: "analyze".into(),
            fraction: None,
        }),
    );

    let result =
        LibraryManager::analyze_track_off_mutex(library, &TrackId::new(track_id.clone()), options);

    match result {
        Ok(source) => match track_summary(&source) {
            Some(track) => {
                publish_evt(buses, Event::TrackAnalyzed(TrackAnalyzed { track }));
            }
            None => publish_error(
                buses,
                "Only file tracks can be analyzed.".into(),
                Some(track_id),
            ),
        },
        Err(err) => publish_error(buses, err.to_string(), Some(track_id)),
    }
}

/// Queue the standalone stem generation job for one track.
///
/// A no-op when a valid cache already exists, so the UI can fire this without
/// first checking whether the track already has stems.
fn handle_generate_stems(
    cmd: GenerateStems,
    library: &Arc<Mutex<LibraryManager>>,
    buses: &LibraryBuses,
) {
    let track_id = cmd.track_id;

    // Publish the queued phase before enqueueing so the UI shows a loader even
    // if the job turns out to be a no-op against an existing cache.
    publish_evt(
        buses,
        Event::TrackProgress(TrackProgress {
            track_id: track_id.clone(),
            phase: "stems_queued".into(),
            fraction: None,
        }),
    );
    if !buses.queue_stem(track_id.clone()) {
        // No serial queue installed (worker spawned without stem thread, e.g. in
        // some unit-test harnesses): fall back to a one-off thread so the job
        // still runs.
        spawn_stem_ensure_job(Arc::clone(library), buses.clone(), track_id);
    }
}

/// Single stem job: decode/Demucs off the library mutex, then report ready/failed.
fn run_stem_ensure_job(library: &Arc<Mutex<LibraryManager>>, buses: &LibraryBuses, track_id: &str) {
    let stems_root = buses.stems_root();
    let models_root = buses.models_root();
    let stem_settings = buses.stems_settings();
    let format = stem_settings.format;
    let model = stem_settings.model;
    let scnet_overlap = stem_settings.scnet_overlap;
    let track_id_for_cb = track_id.to_string();
    let buses_cb = buses.clone();
    let progress: crate::StemProgressFn = Arc::new(move |phase, fraction| {
        publish_evt(
            &buses_cb,
            Event::TrackProgress(TrackProgress {
                track_id: track_id_for_cb.clone(),
                phase: phase.to_string(),
                fraction,
            }),
        );
    });
    let result = crate::ensure_track_stems_with_progress(
        library,
        &TrackId::new(track_id),
        &stems_root,
        &models_root,
        &format,
        &model,
        &scnet_overlap,
        Some(progress),
    );
    match result {
        Ok(()) => {
            publish_evt(
                buses,
                Event::TrackProgress(TrackProgress {
                    track_id: track_id.to_string(),
                    phase: "stems_ready".into(),
                    fraction: Some(1.0),
                }),
            );
        }
        Err(err) => {
            let message = err.to_string();
            publish_evt(
                buses,
                Event::TrackProgress(TrackProgress {
                    track_id: track_id.to_string(),
                    phase: "stems_failed".into(),
                    fraction: None,
                }),
            );
            publish_error(buses, message, Some(track_id.to_string()));
        }
    }
}

/// Drain the serial stem queue one job at a time.
fn stem_thread_loop(
    rx: std::sync::mpsc::Receiver<String>,
    library: Arc<Mutex<LibraryManager>>,
    buses: LibraryBuses,
    shutdown: Arc<AtomicBool>,
) {
    while !shutdown.load(Ordering::Relaxed) {
        match rx.recv_timeout(RECV_TIMEOUT) {
            Ok(track_id) => run_stem_ensure_job(&library, &buses, &track_id),
            Err(std::sync::mpsc::RecvTimeoutError::Timeout) => continue,
            Err(std::sync::mpsc::RecvTimeoutError::Disconnected) => break,
        }
    }
}

/// Fallback one-off stem thread for contexts without the serial queue.
fn spawn_stem_ensure_job(
    library: Arc<Mutex<LibraryManager>>,
    buses: LibraryBuses,
    track_id: String,
) {
    let _ = thread::Builder::new()
        .name(format!("stems-ensure-{track_id}"))
        .spawn(move || {
            run_stem_ensure_job(&library, &buses, &track_id);
        });
}

fn handle_save_track_cue(
    cmd: SaveTrackCue,
    library: &Arc<Mutex<LibraryManager>>,
    buses: &LibraryBuses,
) {
    let SaveTrackCue {
        track_id,
        position_ms,
    } = cmd;
    let result = {
        let lib = library.lock().unwrap_or_else(|e| e.into_inner());
        lib.save_track_cue(&TrackId::new(track_id.clone()), position_ms)
    };
    if let Err(err) = result {
        publish_error(buses, err.to_string(), Some(track_id));
    }
}

fn handle_save_hot_cue(
    cmd: SaveTrackHotCue,
    library: &Arc<Mutex<LibraryManager>>,
    buses: &LibraryBuses,
) {
    let SaveTrackHotCue {
        track_id,
        slot,
        position_ms,
        loop_length_beats,
        color,
        label,
    } = cmd;

    let id = TrackId::new(track_id.clone());
    let mut write_back = None;
    let result = {
        let lib = library.lock().unwrap_or_else(|e| e.into_inner());
        lib.save_track_hot_cue(&id, slot, position_ms, loop_length_beats, color, label)
            .and_then(|_| {
                write_back = crate::tags::plan_for_track(&lib, &id, false);
                lib.list_track_hot_cues(&id)
            })
    };
    execute_write_back(write_back, library);
    publish_hot_cues_result(buses, track_id, result);
}

fn handle_delete_hot_cue(
    cmd: DeleteTrackHotCue,
    library: &Arc<Mutex<LibraryManager>>,
    buses: &LibraryBuses,
) {
    let DeleteTrackHotCue { track_id, slot } = cmd;

    let id = TrackId::new(track_id.clone());
    let mut write_back = None;
    let result = {
        let lib = library.lock().unwrap_or_else(|e| e.into_inner());
        lib.delete_track_hot_cue(&id, slot).and_then(|_| {
            write_back = crate::tags::plan_for_track(&lib, &id, false);
            lib.list_track_hot_cues(&id)
        })
    };
    execute_write_back(write_back, library);
    publish_hot_cues_result(buses, track_id, result);
}

fn handle_save_loop(
    cmd: SaveTrackLoop,
    library: &Arc<Mutex<LibraryManager>>,
    buses: &LibraryBuses,
) {
    let SaveTrackLoop {
        track_id,
        slot,
        in_ms,
        out_ms,
        label,
        color,
    } = cmd;

    let id = TrackId::new(track_id.clone());
    let mut write_back = None;
    let result = {
        let lib = library.lock().unwrap_or_else(|e| e.into_inner());
        let saved = if slot == AUTO_LOOP_SLOT {
            lib.auto_save_track_loop(&id, in_ms, out_ms)
        } else {
            lib.save_track_loop(&id, slot, in_ms, out_ms, label, color)
        };
        saved.and_then(|_| {
            // Automatic loop memory is not an explicit saved loop: allocating it
            // must not rewrite (or evict) the file's saved loops.
            if slot != AUTO_LOOP_SLOT {
                write_back = crate::tags::plan_for_track(&lib, &id, false);
            }
            lib.list_track_loops(&id)
        })
    };
    execute_write_back(write_back, library);
    publish_loops_result(buses, track_id, result);
}

fn handle_delete_loop(
    cmd: DeleteTrackLoop,
    library: &Arc<Mutex<LibraryManager>>,
    buses: &LibraryBuses,
) {
    let DeleteTrackLoop { track_id, slot } = cmd;

    let id = TrackId::new(track_id.clone());
    let mut write_back = None;
    let result = {
        let lib = library.lock().unwrap_or_else(|e| e.into_inner());
        // Deleting an automatic loop row is DB-only too; the slot is all the
        // command carries, so the row tells us whether it was automatic.
        let was_auto = lib
            .list_track_loops(&id)
            .ok()
            .and_then(|rows| rows.into_iter().find(|row| row.slot_index == slot))
            .is_some_and(|row| row.auto_saved);
        lib.delete_track_loop(&id, slot).and_then(|_| {
            if !was_auto {
                write_back = crate::tags::plan_for_track(&lib, &id, false);
            }
            lib.list_track_loops(&id)
        })
    };
    execute_write_back(write_back, library);
    publish_loops_result(buses, track_id, result);
}

fn handle_save_beat_grid(
    cmd: SaveBeatGrid,
    library: &Arc<Mutex<LibraryManager>>,
    buses: &LibraryBuses,
) {
    let SaveBeatGrid {
        track_id,
        bpm,
        first_beat_secs,
        replace,
    } = cmd;

    let id = TrackId::new(track_id.clone());
    // Tag write-back is planned under the lock but executed after it is released.
    let mut write_back = None;
    let result = {
        let lib = library.lock().unwrap_or_else(|e| e.into_inner());
        lib.save_track_beat_grid(&id, bpm, first_beat_secs, replace)
            .and_then(|grid| {
                // The stored row already carries the manual BPM, so the plan can
                // read it back instead of keeping a stale ad-hoc override.
                write_back = crate::tags::plan_for_track(&lib, &id, true);
                let source = lib.get_track(&id)?;
                Ok((grid, source))
            })
    };
    // File I/O for tag write-back runs after the manager lock is released.
    execute_write_back(write_back, library);
    publish_beat_grid_result(buses, track_id, result);
}

/// Run a planned file mirror after the manager lock is gone.
///
/// Best-effort: the DB mutation and its published result stand even when the
/// file cannot be written.
fn execute_write_back(
    plan: Option<crate::tags::TagWritePlan>,
    library: &Arc<Mutex<LibraryManager>>,
) {
    if let Some(plan) = plan {
        plan.execute_off_mutex(library);
    }
}

fn publish_beat_grid_result(
    buses: &LibraryBuses,
    track_id: String,
    result: crate::Result<(crate::CanonicalBeatGrid, Option<AudioSource>)>,
) {
    match result {
        Ok((grid, source)) => {
            let beat_grid = BeatGrid {
                source: grid.source,
                covered_to_ms: grid.covered_to_ms,
                segments: grid
                    .segments
                    .into_iter()
                    .map(|segment| BeatSegment {
                        segment_index: segment.segment_index,
                        start_time_ms: segment.start_time_ms,
                        bpm: segment.bpm,
                        beats_per_bar: segment.beats_per_bar,
                        beat_unit: segment.beat_unit,
                        start_beat_index: segment.start_beat_index,
                        beats_to_next: segment.beats_to_next,
                        downbeat_offset_beats: segment.downbeat_offset_beats,
                    })
                    .collect(),
            };
            publish_evt(
                buses,
                Event::BeatGridChanged(BeatGridChanged {
                    track_id: track_id.clone(),
                    beat_grid,
                }),
            );
            if let Some(source) = source {
                if let Some(track) = track_summary(&source) {
                    publish_evt(buses, Event::TrackUpdated(TrackUpdated { track }));
                }
            }
        }
        Err(err) => publish_error(buses, err.to_string(), Some(track_id)),
    }
}

fn publish_hot_cues_result(
    buses: &LibraryBuses,
    track_id: String,
    result: crate::Result<Vec<HotCueRecord>>,
) {
    match result {
        Ok(rows) => {
            publish_evt(
                buses,
                Event::HotCuesChanged(HotCuesChanged {
                    track_id,
                    hot_cues: rows.into_iter().map(hot_cue_from_record).collect(),
                }),
            );
        }
        Err(err) => publish_error(buses, err.to_string(), Some(track_id)),
    }
}

fn publish_loops_result(
    buses: &LibraryBuses,
    track_id: String,
    result: crate::Result<Vec<LoopRecord>>,
) {
    match result {
        Ok(rows) => {
            publish_evt(
                buses,
                Event::LoopsChanged(LoopsChanged {
                    track_id,
                    loops: rows.into_iter().map(saved_loop_from_record).collect(),
                }),
            );
        }
        Err(err) => publish_error(buses, err.to_string(), Some(track_id)),
    }
}

fn hot_cue_from_record(record: HotCueRecord) -> HotCue {
    HotCue {
        slot: record.slot_index,
        position_ms: record.position_ms,
        loop_length_beats: record.loop_length_beats,
        color: record.color,
        label: record.label,
    }
}

fn saved_loop_from_record(record: LoopRecord) -> SavedLoop {
    SavedLoop {
        slot: record.slot_index,
        in_ms: record.in_ms,
        out_ms: record.out_ms,
        label: record.label,
        color: record.color,
    }
}

/// Publish one egress event, reporting a dead lane instead of hiding it.
///
/// The library worker cannot fail at this boundary: a closed bus means the host
/// went away, which must not stop an analysis or a save already in flight. A
/// poisoned lane is a bug worth a log line, so it is reported either way.
fn publish_evt(buses: &LibraryBuses, event: Event) {
    if let Err(err) = buses.publish_evt(event) {
        tracing::error!(error = %err, "event bus publication failed");
    }
}

fn publish_error(buses: &LibraryBuses, message: String, track_id: Option<String>) {
    publish_evt(
        buses,
        Event::Error(Error {
            message,
            track_id,
            deck: None,
        }),
    );
}

fn track_summary(source: &AudioSource) -> Option<TrackSummary> {
    let file = source.file()?;
    let metadata = source.metadata();
    let display_name = match (&metadata.artist, &metadata.title) {
        (Some(artist), Some(title)) => format!("{artist} — {title}"),
        (_, Some(title)) => title.clone(),
        _ => file
            .path()
            .file_name()
            .map(|name| name.to_string_lossy().into_owned())
            .unwrap_or_else(|| source.id().as_str().to_string()),
    };
    Some(TrackSummary {
        id: source.id().as_str().to_string(),
        display_name,
        artist: metadata.artist.clone(),
        title: metadata.title.clone(),
        album: metadata.album.clone(),
        genre: metadata.genre.clone(),
        bpm: metadata.bpm,
        key: metadata.key.clone(),
        duration_ms: metadata.duration_ms,
        path: file.path().to_string_lossy().into_owned(),
        isrc: metadata.isrc.clone(),
        rating: metadata.rating,
        energy: metadata.energy,
        comment: metadata.comment.clone(),
        year: metadata.year,
        track_number: metadata.track_number,
        disc_number: metadata.disc_number,
        color_label: metadata.color_label.map(|c| c.as_str().to_string()),
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use library_core::FileAudioSource;
    use std::path::PathBuf;

    /// A stream track has no tags to re-read, but its cues and loops are library
    /// rows: refreshing it must republish both and not claim a metadata update.
    #[test]
    fn refreshing_a_stream_track_republishes_cues_without_a_track_update() {
        use bus_api::HotCuesChanged;
        use bus_api::LoopsChanged;
        use bus_api::RefreshTrack;

        let session = crate::LibrarySession::open_in_memory(crate::LibraryConfig::default())
            .expect("session");
        let id = {
            let lib = session.library();
            let lib = lib.lock().unwrap_or_else(|e| e.into_inner());
            let source = lib
                .import_stream(
                    "mixar://stream/1",
                    &library_core::TrackMetadata::default(),
                    None,
                )
                .expect("stream source");
            let id = source.id().clone();
            lib.save_track_hot_cue(&id, 0, 1_500, None, None, Some("Intro".into()))
                .expect("hot cue");
            id
        };

        let mut rx = session.subscribe_evt("test").expect("evt bus");
        session
            .publish_cmd(Command::RefreshTrack(RefreshTrack {
                track_id: id.as_str().to_string(),
            }))
            .expect("cmd bus");

        let (mut hot, mut loops, mut updated, mut error) = (false, false, false, None);
        let deadline = std::time::Instant::now() + std::time::Duration::from_secs(2);
        while std::time::Instant::now() < deadline && !(hot && loops) {
            let Ok(Some(event)) = rx.recv_timeout(std::time::Duration::from_millis(200)) else {
                continue;
            };
            match event.as_ref() {
                Event::HotCuesChanged(HotCuesChanged { track_id, hot_cues })
                    if track_id == id.as_str() =>
                {
                    assert_eq!(hot_cues.len(), 1, "the saved cue comes back");
                    hot = true;
                }
                Event::LoopsChanged(LoopsChanged {
                    track_id,
                    loops: rows,
                }) if track_id == id.as_str() => {
                    assert!(rows.is_empty());
                    loops = true;
                }
                Event::TrackUpdated(_) => updated = true,
                Event::Error(err) => error = Some(format!("{err:?}")),
                _ => {}
            }
        }

        assert!(hot, "hot cues republished for a stream");
        assert!(loops, "loops republished for a stream");
        assert!(!updated, "a stream has no metadata to refresh");
        assert_eq!(error, None, "no error for a stream refresh");
    }

    #[test]
    fn track_summary_carries_new_metadata_fields() {
        let metadata = library_core::TrackMetadata {
            title: Some("Track".into()),
            rating: Some(4),
            energy: Some(7),
            comment: Some("Peak time".into()),
            year: Some(2024),
            track_number: Some(3),
            disc_number: Some(2),
            color_label: Some(library_core::ColorLabel::Aqua),
            ..library_core::TrackMetadata::default()
        };
        let source = AudioSource::File(FileAudioSource::new(
            TrackId::new("t1"),
            PathBuf::from("/music/track.flac"),
            metadata,
        ));

        let summary = track_summary(&source).expect("file track");
        assert_eq!(summary.rating, Some(4));
        assert_eq!(summary.energy, Some(7));
        assert_eq!(summary.comment.as_deref(), Some("Peak time"));
        assert_eq!(summary.year, Some(2024));
        assert_eq!(summary.track_number, Some(3));
        assert_eq!(summary.disc_number, Some(2));
        assert_eq!(summary.color_label.as_deref(), Some("aqua"));

        let empty = AudioSource::File(FileAudioSource::new(
            TrackId::new("t2"),
            PathBuf::from("/music/empty.flac"),
            library_core::TrackMetadata::default(),
        ));
        let empty = track_summary(&empty).expect("file track");
        assert_eq!(empty.rating, None);
        assert_eq!(empty.comment, None);
        assert_eq!(empty.year, None);
        assert_eq!(empty.track_number, None);
        assert_eq!(empty.disc_number, None);
        assert_eq!(empty.color_label, None);
    }
}
