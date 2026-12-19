use crate::backend::create_backend;
use crate::callback::ConsumerCallback;
use crate::config::EngineConfig;
use crate::fader_start::{FaderStartAction, FaderStartConfig, FaderStartState};
use crate::producer::{
    create_device_ring_buffer, producer_thread_loop, start_device_streams, DeviceRateConverter,
    DeviceStreamSetup,
};
use crate::routing::{resolve_plan_rate, DeviceStreamPlan};
use crate::sync::DeckControlState;
use crate::transport::TransportEvent;
use anyhow::Result;
use audio_core::{AudioStream, DeviceId, Sample, StreamParams};
use bus_api::Command;
use bus_api::Event;
use engine_dsp::DspEngine;
use event_bus::EventBus;
use event_bus::Subscriber;
use library::{LibraryBus, LibraryManager};
use rtrb::Producer;
use std::sync::atomic::{AtomicU32, AtomicU64, Ordering};
use std::sync::{Arc, Mutex};
use std::thread::{self, JoinHandle};

// The worker can drain commands after a host replaces the Engine, so epochs
// must not collide across engine instances.
static NEXT_DECK_LOAD_EPOCH: AtomicU64 = AtomicU64::new(1);

/// Cue point (ms) and optional loop region `(start, end)` for status mirroring.
pub(crate) type DeckTransportState = (Option<i32>, Option<(i32, i32)>);

/// Main engine struct
pub struct Engine {
    pub(crate) config: EngineConfig,
    pub(crate) dsp_engine: Option<Arc<Mutex<DspEngine>>>,
    pub(crate) backend: Box<dyn audio_core::AudioBackend>,
    /// One opened stream per resolved device plan (spec §5.3: buses sharing a device share a stream).
    pub(crate) streams: Vec<Box<dyn AudioStream>>,
    pub(crate) producer_thread: Option<JoinHandle<()>>,
    pub(crate) running: Arc<Mutex<bool>>,
    pub(crate) transport_events: Arc<Mutex<Vec<TransportEvent>>>,
    pub(crate) library: Option<Arc<Mutex<LibraryManager>>>,
    /// Optional library cmd bus for deck performance persistence (hot cues / loops).
    pub(crate) library_cmd: Option<LibraryBus>,
    pub(crate) engine_buses: Option<EventBus<Command, Event>>,
    pub(crate) master_deck: usize,
    pub(crate) deck_control: Vec<DeckControlState>,
    deck_load_epochs: Vec<u64>,
    /// Last published `stems_ready` per deck, so the tick emits one `Updated`
    /// when a live producer's first window lands.
    pub(crate) stems_ready_seen: Vec<bool>,
    /// Audibility edge per deck: live stems start (and stop) being what the
    /// deck plays without a command to trigger a republish.
    pub(crate) stems_audible_seen: Vec<bool>,
    pub(crate) soft_takeover: crate::soft_takeover::SoftTakeoverState,
    /// Validated custom curve library installed by settings or the bus.
    pub(crate) curve_library: curve_core::CurveLibrary,
    /// Active crossfader curve selection (compiled tables live in the mixer).
    pub(crate) crossfader_selection: crate::curve_library::CrossfaderCurveSelection,
    /// Active channel-fader curve selection (compiled tables live per channel).
    pub(crate) channel_fader_selection: crate::channel_fader_curve::ChannelFaderCurveSelection,
    /// Active tempo-curve selection per deck (compiled curves live on each deck).
    pub(crate) tempo_curve_selections: Vec<crate::tempo_curve::TempoCurveSelection>,
    /// Active FX level/depth curve selection (compiled curve lives on the FX chain).
    pub(crate) fx_level_selection: crate::fx_level_curve::FxLevelCurveSelection,
    /// CDJ Auto Cue: a deck load moves the playhead to the track cue.
    pub(crate) auto_cue: bool,
    /// Channel-fader start/stop configuration.
    pub(crate) fader_start_cfg: FaderStartConfig,
    /// Latched fader state per deck.
    pub(crate) fader_start_state: FaderStartState,
    /// Decks whose fader-start is handled by a native controller mapping.
    pub(crate) fader_start_native: Vec<bool>,
}

/// Absolute-control readback as wire `0..1` (for soft-takeover compares).
#[derive(Clone, Copy, Debug)]
pub struct DeckStripNorms {
    pub volume: f32,
    pub filter: f32,
    pub gain_trim: f32,
    pub eq_low: f32,
    pub eq_mid: f32,
    pub eq_high: f32,
    pub speed: f32,
    pub headphone_cue: bool,
}

impl Engine {
    /// Create a new engine with the given configuration
    pub fn new(config: EngineConfig) -> Result<Self> {
        Self::new_inner(config, None, None)
    }

    /// Create a new engine wired to the concrete shared library manager.
    pub fn new_with_library(
        config: EngineConfig,
        library: Arc<Mutex<LibraryManager>>,
    ) -> Result<Self> {
        Self::new_inner(config, Some(library), None)
    }

    /// Create an engine with library manager + library cmd bus (performance persistence).
    pub fn new_with_library_bus(
        config: EngineConfig,
        library: Arc<Mutex<LibraryManager>>,
        library_cmd: LibraryBus,
    ) -> Result<Self> {
        Self::new_inner(config, Some(library), Some(library_cmd))
    }

    fn new_inner(
        config: EngineConfig,
        library: Option<Arc<Mutex<LibraryManager>>>,
        library_cmd: Option<LibraryBus>,
    ) -> Result<Self> {
        config.validate()?;
        let num_decks = config.num_decks;
        let backend = create_backend(&config.backend)?;
        // Validate the persisted library up front: a malformed spec must fail
        // construction instead of surfacing as silent fallbacks mid-set.
        let curve_library = crate::curve_library::library_from_spec(&config.curve_library())
            .map_err(|error| anyhow::anyhow!("curve_library: {error}"))?;
        let crossfader_selection = match crate::curve_library::resolve_selection(
            &config.default_crossfader_curve(),
            &curve_library,
        ) {
            Ok(resolved) => resolved.selection,
            Err(error) => {
                tracing::warn!("{error}; using constant_power");
                crate::curve_library::CrossfaderCurveSelection::constant_power()
            }
        };
        let channel_fader_selection = match crate::channel_fader_curve::resolve_channel_fader_curve(
            &config.default_channel_fader_curve(),
            &curve_library,
        ) {
            Ok(resolved) => resolved.selection,
            Err(error) => {
                tracing::warn!("{error}; using linear");
                crate::channel_fader_curve::ChannelFaderCurveSelection::linear()
            }
        };
        let tempo_curve_selection = match crate::tempo_curve::resolve_tempo_curve(
            &config.default_tempo_curve(),
            &curve_library,
        ) {
            Ok(resolved) => resolved.selection,
            Err(error) => {
                tracing::warn!("{error}; using linear");
                crate::tempo_curve::TempoCurveSelection::linear()
            }
        };
        let fx_level_selection = match crate::fx_level_curve::resolve_fx_level_curve(
            &config.default_fx_level_curve(),
            &curve_library,
        ) {
            Ok(resolved) => resolved.selection,
            Err(error) => {
                tracing::warn!("{error}; using linear");
                crate::fx_level_curve::FxLevelCurveSelection::linear()
            }
        };
        let fader_start_cfg = config.fader_start();

        Ok(Self {
            config,
            dsp_engine: None,
            backend,
            streams: Vec::new(),
            producer_thread: None,
            running: Arc::new(Mutex::new(false)),
            transport_events: Arc::new(Mutex::new(Vec::new())),
            library,
            library_cmd,
            engine_buses: None,
            master_deck: 0,
            deck_control: (0..num_decks)
                .map(|_| DeckControlState {
                    quantize: true,
                    ..Default::default()
                })
                .collect(),
            deck_load_epochs: vec![NEXT_DECK_LOAD_EPOCH.fetch_add(1, Ordering::Relaxed); num_decks],
            stems_ready_seen: vec![false; num_decks],
            stems_audible_seen: vec![false; num_decks],
            soft_takeover: crate::soft_takeover::SoftTakeoverState::default(),
            curve_library,
            crossfader_selection,
            channel_fader_selection,
            tempo_curve_selections: (0..num_decks)
                .map(|_| tempo_curve_selection.clone())
                .collect(),
            fx_level_selection,
            auto_cue: true,
            fader_start_cfg,
            fader_start_state: FaderStartState::new(num_decks),
            fader_start_native: vec![false; num_decks],
        })
    }

    /// Epoch of the track (or initial empty state) an unload may act on.
    pub fn deck_load_epoch(&self, deck_id: usize) -> Option<u64> {
        self.deck_load_epochs.get(deck_id).copied()
    }

    pub(crate) fn mark_deck_loaded(&mut self, deck_id: usize) {
        self.deck_load_epochs[deck_id] = NEXT_DECK_LOAD_EPOCH.fetch_add(1, Ordering::Relaxed);
    }

    /// Attach the host-owned bus (a clone is stored on the engine).
    pub fn set_buses(&mut self, buses: EventBus<Command, Event>) {
        self.engine_buses = Some(buses);
    }

    /// Clone of the attached bus, if any.
    pub fn buses(&self) -> Option<EventBus<Command, Event>> {
        self.engine_buses.clone()
    }

    /// Shared library manager handle (clone of the engine-held Arc).
    pub fn library_manager(&self) -> Option<Arc<Mutex<LibraryManager>>> {
        self.library.clone()
    }

    fn require_buses(&self) -> Result<&EventBus<Command, Event>> {
        self.engine_buses
            .as_ref()
            .ok_or_else(|| anyhow::anyhow!("engine buses not attached; call set_buses first"))
    }

    /// Publish one command to its owning worker.
    ///
    /// A refused command comes back in the error: the engine never silently
    /// drops a control change, so the caller decides what to do about it.
    pub fn publish_cmd(&self, command: Command) -> Result<()> {
        self.require_buses()?
            .publish_cmd(command)
            .map_err(anyhow::Error::new)?;
        Ok(())
    }

    /// Publish an egress event.
    pub fn publish_evt(&self, event: Event) -> Result<()> {
        self.require_buses()?
            .publish_evt(event)
            .map(|_report| ())
            .map_err(anyhow::Error::new)?;
        Ok(())
    }

    /// Subscribe to every egress event (host bridge / controller feedback).
    ///
    /// `label` identifies the observer in [`event_bus::BusDiagnostics`].
    pub fn subscribe_evt_all(&self, label: &'static str) -> Result<Subscriber<Arc<Event>>> {
        Ok(self.require_buses()?.subscribe_evt(label)?)
    }

    /// Whether [`Self::start`] has opened streams (producer running).
    pub fn is_running(&self) -> bool {
        *self.running.lock().unwrap_or_else(|e| e.into_inner())
    }

    /// Start the engine
    pub fn start(&mut self) -> Result<()> {
        if !self.streams.is_empty() {
            return Err(anyhow::anyhow!("Engine is already running"));
        }

        tracing::info!("Starting engine with backend: {}", self.backend.name());
        *self.running.lock().expect("running flag mutex poisoned") = true;

        let device_streams = match self.open_device_streams() {
            Ok(setups) => setups,
            Err(e) => {
                *self.running.lock().expect("running flag mutex poisoned") = false;
                return Err(e);
            }
        };

        // Index 0 is the pacing ("master clock") device: `resolve_device_stream_plans` sorts a
        // master-hosting plan first when one exists, so the producer paces off its ring drain.
        let callback_counts: Vec<Arc<AtomicU64>> = device_streams
            .iter()
            .map(|setup| Arc::clone(&setup.callback_count))
            .collect();
        let callback_frames: Vec<Option<Arc<AtomicU32>>> = device_streams
            .iter()
            .map(|setup| setup.callback_frames_atomic.clone())
            .collect();
        let pacing_callback_frames_atomic = callback_frames[0].clone();
        let pacing_sample_rate = device_streams[0].sample_rate;

        let mut streams = Vec::with_capacity(device_streams.len());
        let mut device_producers = Vec::with_capacity(device_streams.len());
        for setup in device_streams {
            streams.push(setup.stream);
            device_producers.push((setup.plan, setup.producer));
        }

        let producer_thread = match self.start_dsp_producer(
            device_producers,
            pacing_sample_rate,
            self.config.buffer_size as usize,
            callback_frames,
            callback_counts,
        ) {
            Ok(thread) => thread,
            Err(e) => {
                self.abort_start(None)?;
                return Err(e);
            }
        };

        if let Err(e) = start_device_streams(
            &mut streams,
            self.config.buffer_size,
            pacing_callback_frames_atomic,
        ) {
            self.abort_start(Some(producer_thread))?;
            return Err(e);
        }

        let stream_count = streams.len();
        self.streams = streams;
        self.producer_thread = Some(producer_thread);

        tracing::info!(
            "Engine started successfully with producer/consumer model ({} device stream(s))",
            stream_count
        );
        Ok(())
    }

    /// Resolve bus/device plans and open one output stream + ring per device.
    ///
    /// Each stream opens at its own resolved rate: the bus's configured rate when it
    /// has one, otherwise the rate the system mixes that device at. The DSP runs at
    /// the master bus's rate; a device on another rate is fed through a resampler in
    /// the producer. A rate the device cannot honour is a start-up error, never a
    /// silent downgrade (WASAPI shared mode is locked to the device mix format unless
    /// the platform resampler is engaged — the user picks the rate in Settings →
    /// Audio). The callback frame count need not match: a backend may only deliver its
    /// own period, and the ring buffer decouples that from the DSP chunk. See
    /// [`producer_thread_loop`].
    fn open_device_streams(&mut self) -> Result<Vec<DeviceStreamSetup>> {
        let devices = self.backend.list_output_devices()?;
        let plans = crate::routing::resolve_device_stream_plans(&self.config.buses, &devices)?;
        let Some(first_plan) = plans.first() else {
            return Err(anyhow::anyhow!("No output device stream plans resolved"));
        };

        // Plans are sorted master-first, so the first device sets the DSP clock.
        let dsp_rate = resolve_plan_rate(first_plan, &devices)?;
        let dsp_chunk_frames = self.config.buffer_size;

        let mut device_streams = Vec::with_capacity(plans.len());
        for mut plan in plans {
            let requested_rate = resolve_plan_rate(&plan, &devices)?;
            let device_chunk_frames =
                crate::producer::resampled_chunk_frames(dsp_chunk_frames, dsp_rate, requested_rate);

            let (producer, consumer) =
                create_device_ring_buffer(device_chunk_frames, plan.channels);

            let callback_count = Arc::new(AtomicU64::new(0));
            let callback = Box::new(ConsumerCallback::new(consumer, Arc::clone(&callback_count)));
            // The device period is one buffer's worth at this stream's rate; a driver that
            // cannot run it is refused rather than asked for more than the buffer holds.
            let params = StreamParams::new(requested_rate, plan.channels, device_chunk_frames);

            // `preferred` keeps the `default` alias so the backend may fall back when
            // the current default device cannot run the stream.
            let stream = self
                .backend
                .open_output_stream(&plan.preferred, &params, callback)
                .map_err(
                    |error| match error.downcast::<audio_core::DeviceBufferSizeError>() {
                        Ok(limit) => buffer_size_error(
                            &plan.device,
                            &limit,
                            dsp_rate,
                            self.config.buffer_size,
                        ),
                        Err(error) => error,
                    },
                )?;

            let device_frames = stream.actual_buffer_size().unwrap_or(device_chunk_frames);
            let sample_rate = stream.actual_sample_rate().unwrap_or(requested_rate);

            tracing::info!(
                "Audio stream opened on device '{}': {} Hz, {} frames/callback, {} channel(s) (requested: {} Hz, {} frame DSP chunk at {} Hz)",
                plan.device.as_str(),
                sample_rate,
                device_frames,
                plan.channels,
                requested_rate,
                self.config.buffer_size,
                dsp_rate
            );

            if device_frames != self.config.buffer_size {
                tracing::info!(
                    "Device '{}' callback period {} frames differs from the {} frame DSP chunk; the ring buffer absorbs the difference",
                    plan.device.as_str(),
                    device_frames,
                    self.config.buffer_size
                );
            }
            if sample_rate != requested_rate {
                return Err(anyhow::anyhow!(
                    "Device '{}' opened at {} Hz but {} Hz is configured for bus '{}'; the device offers {:?} — choose a rate the device supports in Settings → Audio",
                    plan.device.as_str(),
                    sample_rate,
                    requested_rate,
                    plan.routes
                        .iter()
                        .map(|route| route.bus_id.as_str())
                        .collect::<Vec<_>>()
                        .join("', '"),
                    crate::routing::device_info(&devices, &plan.device)?
                        .default_sample_rates
                ));
            }

            // The backend may have fallen back to another device than the planned one
            // (only for `default`); the rate stays what this bus asked for, so such a
            // device converts internally. Say so instead of hiding it.
            if let Some(opened) = stream.device_id() {
                if opened != &plan.device {
                    tracing::warn!(
                        planned = plan.device.as_str(),
                        opened = opened.as_str(),
                        rate_hz = sample_rate,
                        "requested device unavailable; opened another device at the bus's rate"
                    );
                }
            }

            let callback_frames_atomic = stream.callback_frames_atomic();

            // Record the resolved rate so the producer knows whether this device
            // needs a resample stage.
            plan.sample_rate = Some(sample_rate);

            device_streams.push(DeviceStreamSetup {
                plan,
                stream,
                producer,
                callback_count,
                callback_frames_atomic,
                sample_rate,
            });
        }

        Ok(device_streams)
    }

    /// Create the DSP engine and start the producer thread (before any stream starts playback).
    #[allow(clippy::too_many_arguments)]
    fn start_dsp_producer(
        &mut self,
        device_producers: Vec<(DeviceStreamPlan, Producer<Sample>)>,
        sample_rate: u32,
        dsp_chunk_frames: usize,
        callback_frames: Vec<Option<Arc<AtomicU32>>>,
        callback_counts: Vec<Arc<AtomicU64>>,
    ) -> Result<JoinHandle<()>> {
        let dsp_engine = Arc::new(Mutex::new(DspEngine::new(
            sample_rate,
            dsp_chunk_frames as u32,
            self.config.num_decks,
            &self.config.resampler_quality(),
            self.config.sampler_strip_route(),
        )));
        // Resolve the configured default curve before taking the DSP lock; an
        // unknown id falls back to equal power so a stale settings file starts.
        let (default_curve, default_selection) = match crate::curve_library::resolve_selection(
            &self.config.default_crossfader_curve(),
            &self.curve_library,
        ) {
            Ok(resolved) => (resolved.curve, resolved.selection),
            Err(error) => {
                tracing::warn!("{error}; using constant_power");
                let fallback = crate::curve_library::constant_power_selection();
                (fallback.curve, fallback.selection)
            }
        };
        let default_behavior =
            crate::curve_library::behavior_from_setting(self.config.crossfader_behavior());
        // Resolve the channel-fader curve on the control thread too; an
        // unknown or multi-channel id falls back to linear.
        let default_channel_fader = match crate::channel_fader_curve::resolve_channel_fader_curve(
            &self.config.default_channel_fader_curve(),
            &self.curve_library,
        ) {
            Ok(resolved) => resolved,
            Err(error) => {
                tracing::warn!("{error}; using linear");
                crate::channel_fader_curve::linear_channel_fader_curve()
            }
        };
        // Tempo curves are per deck; an unknown or multi-channel id falls back
        // to the historical linear mapping.
        let default_tempo_curve = match crate::tempo_curve::resolve_tempo_curve(
            &self.config.default_tempo_curve(),
            &self.curve_library,
        ) {
            Ok(resolved) => resolved,
            Err(error) => {
                tracing::warn!("{error}; using linear");
                crate::tempo_curve::linear_tempo_curve()
            }
        };
        // The FX level/depth curve is shared by the unit; an unknown or
        // multi-channel id falls back to the historical linear response.
        let default_fx_level = match crate::fx_level_curve::resolve_fx_level_curve(
            &self.config.default_fx_level_curve(),
            &self.curve_library,
        ) {
            Ok(resolved) => resolved,
            Err(error) => {
                tracing::warn!("{error}; using linear");
                crate::fx_level_curve::linear_fx_level_curve()
            }
        };
        {
            let default_range = self.config.default_tempo_range();
            let default_key_lock = self.config.default_key_lock();
            let vinyl_brake = self.config.vinyl_brake_pause();
            let vinyl_brake_stop = self.config.vinyl_brake_stop_secs();
            let mut dsp = dsp_engine.lock().expect("DSP engine mutex poisoned");
            for deck_id in 0..dsp.num_decks() {
                if let Some(deck) = dsp.deck_mut(deck_id) {
                    deck.set_tempo_range(default_range);
                    deck.set_tempo_curve(default_tempo_curve.curve.clone())?;
                    let _ = deck.set_key_lock(default_key_lock);
                    deck.set_vinyl_brake(vinyl_brake, vinyl_brake_stop);
                }
            }
            dsp.mixer_mut().set_master_deck(self.master_deck);
            dsp.mixer_mut()
                .set_crossfader_curve(default_curve.with_behavior(default_behavior));
            dsp.mixer_mut()
                .set_channel_fader_curve(default_channel_fader.curve)?;
            dsp.mixer_mut().set_fx_level_curve(default_fx_level.curve)?;
        }
        self.crossfader_selection = default_selection;
        self.channel_fader_selection = default_channel_fader.selection;
        self.fx_level_selection = default_fx_level.selection;
        self.tempo_curve_selections.resize(
            self.deck_control.len(),
            crate::tempo_curve::TempoCurveSelection::linear(),
        );
        for selection in &mut self.tempo_curve_selections {
            *selection = default_tempo_curve.selection.clone();
        }
        self.dsp_engine = Some(Arc::clone(&dsp_engine));

        // One resampler per device opened off the DSP clock. Built here so a failure
        // to create one fails the start instead of silently dropping the device's audio.
        let converters = device_producers
            .iter()
            .map(|(plan, _)| {
                let device_rate = plan.sample_rate.unwrap_or(sample_rate);
                if device_rate == sample_rate {
                    Ok(None)
                } else {
                    DeviceRateConverter::new(
                        sample_rate,
                        device_rate,
                        plan.channels,
                        dsp_chunk_frames as u32,
                    )
                    .map(Some)
                }
            })
            .collect::<Result<Vec<_>>>()?;

        let running = self.running.clone();
        let transport_events = Arc::clone(&self.transport_events);
        let producer_thread = thread::Builder::new()
            .name("mixar-dsp".into())
            .spawn(move || {
                producer_thread_loop(
                    dsp_engine,
                    device_producers,
                    converters,
                    running,
                    sample_rate,
                    dsp_chunk_frames,
                    callback_frames,
                    callback_counts,
                    transport_events,
                );
            })?;

        // No warm-up sleep: `create_device_ring_buffer` already pre-fills the ring
        // with silence synchronously, and the producer is parked on `filled >=
        // target_fill` until a device callback drains it. A fixed sleep here only
        // added startup latency (200 ms per start, ~46 starts in the test suite).

        Ok(producer_thread)
    }

    /// Tear down a partially started engine after a startup failure.
    fn abort_start(&mut self, producer_thread: Option<JoinHandle<()>>) -> Result<()> {
        *self.running.lock().expect("running flag mutex poisoned") = false;
        if let Some(thread) = producer_thread {
            thread
                .join()
                .map_err(|_| anyhow::anyhow!("Failed to join producer thread"))?;
        }
        self.dsp_engine = None;
        Ok(())
    }

    /// Stop the engine
    pub fn stop(&mut self) -> Result<()> {
        tracing::info!("Stopping engine");

        *self.running.lock().expect("running flag mutex poisoned") = false;
        if let Some(thread) = self.producer_thread.take() {
            thread
                .join()
                .map_err(|_| anyhow::anyhow!("Failed to join producer thread"))?;
        }

        let stream_count = self.streams.len();
        self.streams.clear();
        if stream_count > 0 {
            tracing::info!("Audio stream(s) stopped ({})", stream_count);
        }

        self.dsp_engine = None;
        self.transport_events
            .lock()
            .expect("transport event queue mutex poisoned")
            .clear();

        tracing::info!("Engine stopped");
        Ok(())
    }

    /// Drain transport events posted by the producer thread (track ended, etc.).
    pub fn drain_transport_events(&mut self) -> Vec<TransportEvent> {
        std::mem::take(
            &mut *self
                .transport_events
                .lock()
                .expect("transport event queue mutex poisoned"),
        )
    }

    /// Soft-takeover latch table (absolute MIDI controls).
    pub fn soft_takeover_mut(&mut self) -> &mut crate::soft_takeover::SoftTakeoverState {
        &mut self.soft_takeover
    }

    /// Replace the active channel-fader start/stop configuration.
    ///
    /// Effective changes re-arm all latches; the next value seeds without an
    /// action. Reapplying the same normalized config preserves physical state.
    pub fn set_fader_start_config(&mut self, cfg: FaderStartConfig) {
        let cfg = cfg.clamp();
        if self.fader_start_cfg != cfg {
            self.fader_start_cfg = cfg;
            self.reset_fader_start();
        }
    }

    /// Mark a deck's fader start as controller-native (or re-arm software).
    ///
    /// Only the referenced deck's software latch is re-armed when ownership
    /// changes. Other decks and repeated ownership notifications retain their
    /// state; unknown decks are ignored.
    pub fn set_fader_start_native(&mut self, deck: u16, native: bool) {
        let Some(flag) = self.fader_start_native.get_mut(usize::from(deck)) else {
            tracing::debug!(
                deck,
                configured_decks = self.fader_start_native.len(),
                native,
                "ignoring native fader ownership for unknown deck"
            );
            return;
        };
        if *flag != native {
            *flag = native;
            self.fader_start_state.reset_deck(deck);
        }
    }

    /// Resolve a fader volume into a transport action, if any.
    ///
    /// Decks marked as `fader_start_native` are skipped so controller-native
    /// fader-start handling (Task 3) does not fight the software resolver.
    pub fn fader_start_action(&mut self, deck: u16, volume: f32) -> Option<FaderStartAction> {
        let &native = self.fader_start_native.get(usize::from(deck))?;
        if native {
            return None;
        }
        self.fader_start_state
            .resolve(&self.fader_start_cfg, deck, volume)
    }

    /// Reset every deck's fader-start latch.
    ///
    /// Use for global configuration changes, not load/unload, play/pause or
    /// seek: those do not move the physical fader. In particular, PauseAndCue
    /// seeks internally and must leave the closed latch ready for fader-up.
    pub fn reset_fader_start(&mut self) {
        self.fader_start_state.reset();
    }
}

/// Largest Buffer size Settings offers (`settings_audio_panel.dart`). A device that needs
/// more cannot be satisfied from that screen, and the error says so instead of naming an
/// unreachable value.
const MAX_BUFFER_SIZE: u32 = 2048;

/// Smallest Buffer size (in DSP frames) whose device period meets `min_device_frames`.
///
/// Rounded up to the slider step so the value in the error is one the user can pick, and
/// saturated at `u32::MAX` so extreme rates cannot wrap to 0.
pub(crate) fn required_buffer_size(min_device_frames: u32, device_rate: u32, dsp_rate: u32) -> u32 {
    let frames = u64::from(min_device_frames) * u64::from(dsp_rate);
    let required = frames.div_ceil(u64::from(device_rate.max(1)));
    let step = u64::from(crate::config::BUFFER_SIZE_MULTIPLE);
    let remainder = required % step;
    let rounded = if remainder == 0 {
        required.max(step)
    } else {
        required.saturating_add(step - remainder)
    };
    u32::try_from(rounded).unwrap_or(u32::MAX)
}

/// Turn a backend refusal into the message Settings can act on.
pub(crate) fn buffer_size_error(
    device: &DeviceId,
    limit: &audio_core::DeviceBufferSizeError,
    dsp_rate: u32,
    configured: u32,
) -> anyhow::Error {
    let ms = f64::from(limit.min_frames) * 1_000.0 / f64::from(limit.sample_rate.max(1));
    let needed = required_buffer_size(limit.min_frames, limit.sample_rate, dsp_rate);
    if needed > MAX_BUFFER_SIZE {
        return anyhow::anyhow!(
            "Device '{}' needs a callback period of at least {} frames ({ms:.1} ms at {} Hz), \
             which no Buffer size up to {MAX_BUFFER_SIZE} frames can run. \
             Choose another output device, or a rate it can open, in Settings → Audio.",
            device.as_str(),
            limit.min_frames,
            limit.sample_rate,
        );
    }
    anyhow::anyhow!(
        "Device '{}' needs a callback period of at least {} frames ({ms:.1} ms at {} Hz); \
         Buffer size is {configured} frames. Raise Buffer size to at least {needed} frames in Settings → Audio.",
        device.as_str(),
        limit.min_frames,
        limit.sample_rate,
    )
}

#[cfg(test)]
mod tests;
