import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart'
    show FutureProviderFamily, NotifierProviderFamily, ProviderFamily;
import 'package:gui_flutter/core/models/bus_enums.dart';
import 'package:gui_flutter/core/models/bus_event_payload.dart';
import 'package:gui_flutter/core/models/engine_ui.dart';
import 'package:gui_flutter/core/utils/desktop.dart';
import 'package:gui_flutter/core/utils/fx_params.dart';
import 'package:gui_flutter/core/utils/jog_ticks.dart';
import 'package:gui_flutter/core/utils/performance_modes.dart';
import 'package:gui_flutter/core/utils/track_drag.dart';
import 'package:gui_flutter/providers/library/providers.dart';
import 'package:gui_flutter/providers/mixer/waveform/waveform_providers.dart';
import 'package:gui_flutter/providers/shell/app_notice.dart';
import 'package:gui_flutter/providers/shell/bus_providers.dart';
import 'package:gui_flutter/src/rust/api/engine.dart';
import 'package:gui_flutter/src/rust/api/event_mirrors.dart'
    show SamplerSlotInfo, SavedLoop;
import 'package:gui_flutter/src/rust/api/event_mirrors.dart' as bus;
import 'package:gui_flutter/src/rust/api/library.dart' show LibraryTrackSummary;
import 'package:gui_flutter/widgets/mixer/level_meter.dart';
import 'package:gui_flutter/widgets/mixer/pads/hot_cue_pads.dart';

/// Mirrors that use optimistic absolute cmds + generation rollback.
///
/// `fxRouted` is keyed by deck id; `fxArmed` and `fxDivision` are keyed by FX
/// slot index because the unit is shared by every deck.
enum OptimisticField {
  playing,
  quantize,
  slip,
  stemEq,
  keyLock,
  fxRouted,
  fxArmed,
  fxDivision,
}

class EngineUi extends Notifier<EngineUiSnapshot> {
  /// Per-field / per-deck generation so rollback only runs while our write owns
  /// the mirror. A bus event bumps the token and wins over a failed send.
  final Map<OptimisticField, Map<int, int>> _optimisticGen = {
    for (final field in OptimisticField.values) field: <int, int>{},
  };

  /// Pre-optimistic value per field/deck while a command is in flight.
  ///
  /// `evt.fx` republishes the whole unit on every deck update, so ownership is
  /// revoked only when the published value differs from this base; an
  /// unchanged echo from the engine must not cancel a pending tap.
  final Map<OptimisticField, Map<int, Object>> _optimisticBase = {
    for (final field in OptimisticField.values) field: <int, Object>{},
  };

  int? _activeDeckCount;

  int? get _deckCount => _activeDeckCount;

  /// Track the live profile, independently of settings saved before a restart.
  void setActiveDeckCount(int deckCount) => _activeDeckCount = deckCount;

  @override
  EngineUiSnapshot build() => EngineUiSnapshot.empty;

  void apply(bus.Event event) {
    final position = event.deckPosition;
    if (position != null) {
      final id = position.deck;
      final level = _deckCount;
      if (level != null && id >= level) {
        return;
      }
      ref.read(deckPlayheadsProvider.notifier).put(id, position.positionMs);
      final shadow = position.slipShadowPositionMs;
      if (shadow != null) {
        ref.read(deckSlipShadowsProvider.notifier).put(id, shadow);
      } else {
        ref.read(deckSlipShadowsProvider.notifier).remove(id);
      }
      return;
    }

    final update = event.deckUpdated;
    if (update == null) {
      // Meter ticks arrive ~30 Hz. Keep them off the whole-engine snapshot so
      // every unrelated engine selector does not re-evaluate on each tick.
      if (event.deckLevels case final levels?) {
        final deck = levels.deck;
        final deckCount = _deckCount;
        if (deck != null && deckCount != null && deck >= deckCount) {
          return;
        }
        final next = DeckLevels(
          peakL: levels.peakL,
          peakR: levels.peakR,
          peakHoldL: levels.peakHoldL,
          peakHoldR: levels.peakHoldR,
        );
        if (deck == null) {
          ref.read(engineMasterLevelsProvider.notifier).set(next);
        } else {
          ref.read(engineDeckLevelsProvider.notifier).put(deck, next);
        }
        return;
      }
      state = applyEngineEvent(state, event);
      return;
    }

    final id = update.deck;
    final deckCount = _deckCount;
    if (deckCount != null && id >= deckCount) {
      return;
    }

    // The pre-evt mirror still carries any in-flight optimistic writes.
    final beforeEvt = state;
    state = applyEngineEvent(state, event);

    // Unload before positionMs: a null duration still carries positionMs: 0.
    if (update.durationMs == null) {
      ref.read(deckPlayheadsProvider.notifier).remove(id);
      ref.read(deckSlipShadowsProvider.notifier).remove(id);
    } else if (update.positionMs case final positionMs?) {
      ref.read(deckPlayheadsProvider.notifier).put(id, positionMs);
    }
    if (update.slipShadowPositionMs case final shadow?) {
      ref.read(deckSlipShadowsProvider.notifier).put(id, shadow);
    } else {
      ref.read(deckSlipShadowsProvider.notifier).remove(id);
    }

    // External absolute state supersedes in-flight optimistic ownership.
    _invalidateOptimistic(OptimisticField.playing, id);
    _invalidateOptimistic(OptimisticField.quantize, id);
    _invalidateOptimistic(OptimisticField.slip, id);
    _invalidateOptimistic(OptimisticField.stemEq, id);
    _invalidateOptimistic(OptimisticField.keyLock, id);
    _invalidateOptimistic(OptimisticField.fxRouted, id);

    final publishedFx = update.fx;
    final slots = List<bus.FxSlotState>.of(state.fxSlots);
    var patched = false;
    for (var slot = 0; slot < publishedFx.length; slot++) {
      if (slot >= slots.length) {
        break;
      }
      final published = publishedFx[slot];
      // A deck update covers both decks, so the shared unit is republished
      // even when nothing about it changed; only a payload that moved away
      // from the pre-optimistic value supersedes an in-flight command.
      final armedBase = _optimisticBase[OptimisticField.fxArmed]![slot];
      final keepArmed = armedBase is bool && armedBase == published.enabled;
      if (!keepArmed) {
        _invalidateOptimistic(OptimisticField.fxArmed, slot);
      }
      final divisionBase = _optimisticBase[OptimisticField.fxDivision]![slot];
      final keepDivision =
          divisionBase is int &&
          divisionBase == fxDivisionIndexFrom(published.params);
      if (!keepDivision) {
        _invalidateOptimistic(OptimisticField.fxDivision, slot);
      }
      if ((!keepArmed && !keepDivision) ||
          slot >= beforeEvt.fxSlots.length ||
          slot >= slots.length) {
        continue;
      }
      // The merge above replaced the unit with the engine's pre-command
      // state; restore the values our command still owns so the strip (and
      // the next step derived from it) keeps the optimistic reading.
      final optimistic = beforeEvt.fxSlots[slot];
      var current = slots[slot];
      if (keepArmed && current.enabled != optimistic.enabled) {
        current = bus.FxSlotState(
          kind: current.kind,
          enabled: optimistic.enabled,
          wet: current.wet,
          params: current.params,
        );
        patched = true;
      }
      if (keepDivision &&
          optimistic.params.isNotEmpty &&
          (current.params.isEmpty ||
              current.params.first != optimistic.params.first)) {
        final params = Float32List.fromList(current.params);
        if (params.isNotEmpty) {
          params[0] = optimistic.params.first;
          current = bus.FxSlotState(
            kind: current.kind,
            enabled: current.enabled,
            wet: current.wet,
            params: params,
          );
          patched = true;
        }
      }
      slots[slot] = current;
    }
    if (patched) {
      state = state.copyWith(fxSlots: slots);
    }
  }

  /// Claim ownership after an optimistic mirror write; returns a generation.
  ///
  /// [base] is the mirrored value before the write, used to tell an unchanged
  /// engine republish from a real supersede.
  int claimOptimistic(OptimisticField field, int deckId, {Object? base}) {
    if (base != null) {
      _optimisticBase[field]![deckId] = base;
    }
    final map = _optimisticGen[field]!;
    final next = (map[deckId] ?? 0) + 1;
    map[deckId] = next;
    return next;
  }

  bool isOptimisticCurrent(OptimisticField field, int deckId, int generation) =>
      (_optimisticGen[field]![deckId] ?? 0) == generation;

  void _invalidateOptimistic(OptimisticField field, int deckId) {
    _optimisticBase[field]!.remove(deckId);
    final map = _optimisticGen[field]!;
    map[deckId] = (map[deckId] ?? 0) + 1;
  }

  void setRunning(bool running) => state = state.copyWith(running: running);

  /// Optimistic write for a deck's FX routing switch; engine evts supersede it.
  void setFxRouted(int deckId, bool value) {
    final next = Map<int, MixerChannelUi>.from(state.channels);
    next[deckId] = state.channelFor(deckId).withFxRouted(value);
    state = state.copyWith(channels: next);
  }

  /// Optimistic write for the shared unit's arm flag (`slot` = chain index).
  ///
  /// No-op until a snapshot describes that slot, so the strip keeps showing the
  /// engine's state instead of inventing one.
  void setFxUnitArmed(int slot, bool value) {
    if (slot >= state.fxSlots.length) {
      return;
    }
    final current = state.fxSlots[slot];
    if (current.enabled == value) {
      return;
    }
    final next = List<bus.FxSlotState>.from(state.fxSlots);
    next[slot] = bus.FxSlotState(
      kind: current.kind,
      enabled: value,
      wet: current.wet,
      params: current.params,
    );
    state = state.copyWith(fxSlots: next);
  }

  /// Optimistic BEAT division (knob 0) for the shared unit's [slot].
  void setFxUnitDivisionNorm(int slot, double divisionNorm) {
    if (slot >= state.fxSlots.length) {
      return;
    }
    final current = state.fxSlots[slot];
    if (current.params.isEmpty || current.params[0] == divisionNorm) {
      return;
    }
    final params = Float32List.fromList(current.params)..[0] = divisionNorm;
    final next = List<bus.FxSlotState>.from(state.fxSlots);
    next[slot] = bus.FxSlotState(
      kind: current.kind,
      enabled: current.enabled,
      wet: current.wet,
      params: params,
    );
    state = state.copyWith(fxSlots: next);
  }

  void setDeckTrackPath(int deckId, String? path) {
    final next = Map<int, String>.from(state.trackPaths);
    if (path == null || path.isEmpty) {
      next.remove(deckId);
    } else {
      next[deckId] = path;
    }
    state = state.copyWith(trackPaths: next);
  }

  void setDeckTrackId(int deckId, String? trackId) {
    final next = Map<int, String>.from(state.trackIds);
    if (trackId == null || trackId.isEmpty) {
      next.remove(deckId);
    } else {
      next[deckId] = trackId;
    }
    state = state.copyWith(trackIds: next);
  }

  /// Optimistic unload: drop everything that identifies a loaded track, so the
  /// cover and the track-info card stop claiming a track before the engine's
  /// own empty snapshot arrives. Mirrors what `DeckUpdated` with a null
  /// duration clears.
  void clearDeck(int deckId) {
    final trackPaths = Map<int, String>.from(state.trackPaths)..remove(deckId);
    final trackIds = Map<int, String>.from(state.trackIds)..remove(deckId);
    final durations = Map<int, int>.from(state.durationMs)..remove(deckId);
    final playing = Map<int, bool>.from(state.playing)..[deckId] = false;
    final loudness = Map<int, double>.from(state.loudnessLufs)..remove(deckId);
    final autoGain = Map<int, double>.from(state.autoGainDb)..remove(deckId);
    final levels = Map<int, DeckLevels>.from(state.levels)
      ..[deckId] = zeroDeckLevels;
    state = state.copyWith(
      trackPaths: trackPaths,
      trackIds: trackIds,
      durationMs: durations,
      playing: playing,
      loudnessLufs: loudness,
      autoGainDb: autoGain,
      levels: levels,
      // An unloaded deck plays no stems, so the ST key must not stay armed
      // until the engine's own DeckUpdated lands.
      stemsAudible: Map<int, bool>.from(state.stemsAudible)..remove(deckId),
      stemEqEnabled: Map<int, bool>.from(state.stemEqEnabled)..remove(deckId),
    );
    // An ST tap in flight must not resurrect the flag on the unloaded deck.
    _invalidateOptimistic(OptimisticField.stemEq, deckId);
    ref.read(engineDeckLevelsProvider.notifier).remove(deckId);
  }

  void setJogTouching(int deckId, bool touching) {
    if (state.jogTouchingFor(deckId) == touching) {
      return;
    }
    final next = Map<int, bool>.from(state.jogTouching);
    next[deckId] = touching;
    state = state.copyWith(jogTouching: next);
  }

  /// Optimistic mirror before absolute play/pause; A bus event reconciles.
  void setPlaying(int deckId, bool playing) {
    if (state.isPlaying(deckId) == playing) {
      return;
    }
    final next = Map<int, bool>.from(state.playing);
    next[deckId] = playing;
    state = state.copyWith(playing: next);
  }

  /// Optimistic mirror before absolute setQuantize; A bus event reconciles.
  void setQuantize(int deckId, bool enabled) {
    if (state.quantizeFor(deckId) == enabled) {
      return;
    }
    final next = Map<int, bool>.from(state.quantize);
    next[deckId] = enabled;
    state = state.copyWith(quantize: next);
  }

  /// Optimistic mirror before absolute setSlip; A bus event reconciles.
  void setSlipEnabled(int deckId, bool enabled) {
    if (state.slipEnabledFor(deckId) == enabled) {
      return;
    }
    final next = Map<int, bool>.from(state.slipEnabled);
    next[deckId] = enabled;
    state = state.copyWith(slipEnabled: next);
  }

  /// Optimistic mirror before absolute setStemEqEnabled; a bus event reconciles.
  void setStemEqEnabled(int deckId, bool enabled) {
    if (state.stemEqEnabledFor(deckId) == enabled) {
      return;
    }
    final next = Map<int, bool>.from(state.stemEqEnabled);
    next[deckId] = enabled;
    state = state.copyWith(stemEqEnabled: next);
  }

  /// Optimistic mirror before absolute setKeyLock; A bus event reconciles.
  void setKeyLock(int deckId, bool enabled) {
    if (state.keyLockFor(deckId) == enabled) {
      return;
    }
    final next = Map<int, bool>.from(state.keyLocks);
    next[deckId] = enabled;
    state = state.copyWith(keyLocks: next);
  }

  /// Drop all mirrored state for a deck removed by a profile change.
  void clearDeckState(int deckId) {
    Map<int, T> withoutDeck<T>(Map<int, T> values) =>
        Map<int, T>.from(values)..remove(deckId);

    state = state.copyWith(
      trackPaths: withoutDeck(state.trackPaths),
      playing: withoutDeck(state.playing),
      channels: withoutDeck(state.channels),
      levels: withoutDeck(state.levels),
      trackIds: withoutDeck(state.trackIds),
      durationMs: withoutDeck(state.durationMs),
      speeds: withoutDeck(state.speeds),
      tempoRanges: withoutDeck(state.tempoRanges),
      keyLocks: withoutDeck(state.keyLocks),
      keyShifts: withoutDeck(state.keyShifts),
      keyboardPages: withoutDeck(state.keyboardPages),
      keyShiftPages: withoutDeck(state.keyShiftPages),
      keyboardRoots: withoutDeck(state.keyboardRoots),
      padModes: withoutDeck(state.padModes),
      stemsAudible: withoutDeck(state.stemsAudible),
      stemsReady: withoutDeck(state.stemsReady),
      stemsLive: withoutDeck(state.stemsLive),
      stemMute: withoutDeck(state.stemMute),
      stemIsolate: withoutDeck(state.stemIsolate),
      syncModes: withoutDeck(state.syncModes),
      activeLoops: withoutDeck(state.activeLoops),
      pendingLoopInMs: withoutDeck(state.pendingLoopInMs),
      quantize: withoutDeck(state.quantize),
      slipEnabled: withoutDeck(state.slipEnabled),
      stemEqEnabled: withoutDeck(state.stemEqEnabled),
      jogTouching: withoutDeck(state.jogTouching),
      loudnessLufs: withoutDeck(state.loudnessLufs),
      autoGainDb: withoutDeck(state.autoGainDb),
      activeSamplerBankIds: withoutDeck(state.activeSamplerBankIds),
      samplerSlots: withoutDeck(state.samplerSlots),
      masterDeck: state.masterDeck == deckId ? 0 : state.masterDeck,
    );
    for (final field in [
      OptimisticField.playing,
      OptimisticField.quantize,
      OptimisticField.slip,
      OptimisticField.stemEq,
      OptimisticField.keyLock,
      OptimisticField.fxRouted,
    ]) {
      _invalidateOptimistic(field, deckId);
    }
    ref.read(deckPlayheadsProvider.notifier).remove(deckId);
    ref.read(deckSlipShadowsProvider.notifier).remove(deckId);
    ref.read(deckLoadInFlightProvider.notifier).remove(deckId);
    ref.read(deckLoadGenerationProvider.notifier).invalidate(deckId);
    ref.read(engineDeckLevelsProvider.notifier).remove(deckId);
  }
}

final engineUiProvider = NotifierProvider<EngineUi, EngineUiSnapshot>(
  EngineUi.new,
);

class DeckPlayheads extends Notifier<Map<int, int>> {
  @override
  Map<int, int> build() => const {};

  void put(int deckId, int ms) {
    if (state[deckId] == ms) {
      return;
    }
    state = {...state, deckId: ms};
  }

  void remove(int deckId) {
    if (!state.containsKey(deckId)) {
      return;
    }
    state = {...state}..remove(deckId);
  }
}

final deckPlayheadsProvider = NotifierProvider<DeckPlayheads, Map<int, int>>(
  DeckPlayheads.new,
);

class DeckSlipShadows extends Notifier<Map<int, int>> {
  @override
  Map<int, int> build() => const {};

  void put(int deckId, int ms) {
    if (state[deckId] == ms) {
      return;
    }
    state = {...state, deckId: ms};
  }

  void remove(int deckId) {
    if (!state.containsKey(deckId)) {
      return;
    }
    state = {...state}..remove(deckId);
  }
}

final deckSlipShadowsProvider =
    NotifierProvider<DeckSlipShadows, Map<int, int>>(DeckSlipShadows.new);

/// Per-deck peak meters, updated at the engine meter rate.
///
/// Separate from [engineUiProvider] so a 30 Hz meter tick does not invalidate
/// the dozens of unrelated selects watching playback, channel, FX and library
/// state.
class EngineDeckLevels extends Notifier<Map<int, DeckLevels>> {
  @override
  Map<int, DeckLevels> build() => const {};

  void put(int deckId, DeckLevels levels) {
    final previous = state[deckId];
    if (previous != null && previous == levels) {
      return;
    }
    state = {...state, deckId: levels};
  }

  void remove(int deckId) {
    if (!state.containsKey(deckId)) {
      return;
    }
    state = {...state}..remove(deckId);
  }
}

final engineDeckLevelsProvider =
    NotifierProvider<EngineDeckLevels, Map<int, DeckLevels>>(
      EngineDeckLevels.new,
    );

class EngineMasterLevels extends Notifier<DeckLevels> {
  @override
  DeckLevels build() => zeroDeckLevels;

  void set(DeckLevels levels) {
    if (state == levels) {
      return;
    }
    state = levels;
  }
}

final engineMasterLevelsProvider =
    NotifierProvider<EngineMasterLevels, DeckLevels>(EngineMasterLevels.new);

final ProviderFamily<int, int> deckPositionMsProvider =
    Provider.family<int, int>(
      (ref, deckId) =>
          ref.watch(deckPlayheadsProvider.select((m) => m[deckId] ?? 0)),
    );

final ProviderFamily<String?, int> deckTrackIdProvider =
    Provider.family<String?, int>(
      (ref, deckId) =>
          ref.watch(engineUiProvider.select((s) => s.trackIdFor(deckId))),
    );

final ProviderFamily<int?, int> deckDurationMsProvider =
    Provider.family<int?, int>(
      (ref, deckId) =>
          ref.watch(engineUiProvider.select((s) => s.durationMsFor(deckId))),
    );

final ProviderFamily<double, int> deckSpeedRatioProvider =
    Provider.family<double, int>((ref, deckId) {
      // The engine's actual playback ratio includes the tempo-sync override.
      // Deriving it from `speed` × `tempoRange` saturates at the fader edge,
      // which would scale the waveform grid/scroll at the wrong tempo when a
      // synced deck needs a ratio outside its tempo range.
      return ref.watch(
        engineUiProvider.select((s) => s.playbackRatioFor(deckId)),
      );
    });

final engineRunningProvider = Provider<bool>(
  (ref) => ref.watch(engineUiProvider.select((s) => s.running)),
);

final ProviderFamily<String?, int> deckTrackTitleProvider =
    Provider.family<String?, int>((ref, deckId) {
      final lib = ref.watch(deckLibraryTrackProvider(deckId));
      final libTitle = lib?.title?.trim();
      if (libTitle != null && libTitle.isNotEmpty) {
        return libTitle;
      }
      if (lib != null) {
        final fromLibPath = fileStemFromPath(lib.path);
        if (fromLibPath.isNotEmpty) {
          return fromLibPath;
        }
      }
      final path = ref.watch(
        engineUiProvider.select((s) => s.trackPathFor(deckId)),
      );
      if (path == null || path.isEmpty) {
        return null;
      }
      final stem = fileStemFromPath(path);
      return stem.isEmpty ? null : stem;
    });

final ProviderFamily<bool, int> deckHasTrackProvider =
    Provider.family<bool, int>(
      (ref, deckId) => ref.watch(
        engineUiProvider.select(
          (s) =>
              s.durationMsFor(deckId) != null ||
              s.trackIdFor(deckId) != null ||
              s.trackPathFor(deckId) != null,
        ),
      ),
    );

/// Decks whose engine load is still in flight (drop/load started, not finished).
class DeckLoadInFlight extends Notifier<Map<int, int>> {
  @override
  Map<int, int> build() => const {};

  void set(int deckId, bool loading) {
    final n = state[deckId] ?? 0;
    if (loading) {
      state = {...state, deckId: n + 1};
      return;
    }
    if (n <= 1) {
      if (n == 0) {
        return;
      }
      state = {...state}..remove(deckId);
      return;
    }
    state = {...state, deckId: n - 1};
  }

  void remove(int deckId) {
    if (!state.containsKey(deckId)) {
      return;
    }
    state = {...state}..remove(deckId);
  }
}

final deckLoadInFlightProvider =
    NotifierProvider<DeckLoadInFlight, Map<int, int>>(DeckLoadInFlight.new);

/// Per-deck monotonic load generation. Stale engine loads and chrome commits check this.
class DeckLoadGeneration extends Notifier<Map<int, int>> {
  @override
  Map<int, int> build() => const {};

  /// Begin a load attempt; returns its generation token.
  int begin(int deckId) {
    final next = (state[deckId] ?? 0) + 1;
    state = {...state, deckId: next};
    return next;
  }

  bool isCurrent(int deckId, int generation) => state[deckId] == generation;

  void invalidate(int deckId) {
    state = {...state, deckId: (state[deckId] ?? 0) + 1};
  }
}

final deckLoadGenerationProvider =
    NotifierProvider<DeckLoadGeneration, Map<int, int>>(DeckLoadGeneration.new);

/// Narrow engine ops for deck load — production wraps [EngineTransport]; tests
/// override [deckLoadTransportProvider] with a fake.
abstract class DeckLoadTransport {
  Future<void> loadLibraryTrack({required int deckId, required String trackId});

  Future<void> loadPath({required int deckId, required String path});
}

class _EngineDeckLoadTransport implements DeckLoadTransport {
  new(this._engine);

  final EngineTransport _engine;

  @override
  Future<void> loadLibraryTrack({
    required int deckId,
    required String trackId,
  }) => _engine.loadLibraryTrack(deckId: deckId, trackId: trackId);

  @override
  Future<void> loadPath({required int deckId, required String path}) =>
      _engine.loadPath(deckId: deckId, path: path);
}

final deckLoadTransportProvider = FutureProvider<DeckLoadTransport?>((
  ref,
) async {
  final engine = await ref.watch(engineTransportProvider.future);
  if (engine == null) {
    return null;
  }
  return _EngineDeckLoadTransport(engine);
});

final ProviderFamily<bool, int> deckLoadingProvider =
    Provider.family<bool, int>(
      (ref, deckId) => ref.watch(
        deckLoadInFlightProvider.select((m) => (m[deckId] ?? 0) > 0),
      ),
    );

/// True while the engine is loading this deck, or its overview / beat grid
/// is still fetching after the track id lands.
final ProviderFamily<bool, int> deckSkeletonProvider =
    Provider.family<bool, int>((ref, deckId) {
      if (ref.watch(deckLoadingProvider(deckId))) {
        return true;
      }
      final trackId = ref.watch(deckTrackIdProvider(deckId));
      if (trackId == null) {
        return false;
      }
      return ref.watch(waveformOverviewProvider(trackId)).isLoading ||
          ref.watch(beatGridLoadingProvider(trackId));
    });

final ProviderFamily<double?, int> deckBpmProvider =
    Provider.family<double?, int>((ref, deckId) {
      final trackId = ref.watch(deckTrackIdProvider(deckId));
      if (trackId == null) {
        return null;
      }
      return ref.watch(beatGridProvider(trackId))?.bpm;
    });

final ProviderFamily<bool, int> deckPlayingProvider =
    Provider.family<bool, int>(
      (ref, deckId) =>
          ref.watch(engineUiProvider.select((s) => s.isPlaying(deckId))),
    );

final ProviderFamily<PadMode, int> deckPadModeProvider =
    Provider.family<PadMode, int>(
      (ref, deckId) =>
          ref.watch(engineUiProvider.select((s) => s.padModeFor(deckId))),
    );

/// Which performance surface a deck's panel is showing, for waveform emphasis.
///
/// `null` means no panel is reporting a selection (or the panel unmounted),
/// so the lane keeps the neutral grid. Keyed by deck so two decks on the same
/// track never share emphasis.
class DeckPerformanceModeNotifier extends Notifier<DeckPerformanceMode?> {
  new(this.deckId);

  final int deckId;

  @override
  DeckPerformanceMode? build() => null;

  void show(DeckPerformanceMode? mode) {
    if (state != mode) {
      state = mode;
    }
  }

  /// Clears the reported surface from outside a widget build phase.
  ///
  /// Provider writes are forbidden while the tree is finalizing, so the panel
  /// calls this from a post-frame callback after it unmounts. A provider that
  /// was disposed with its container is left alone.
  void clear() {
    if (!ref.mounted) {
      return;
    }
    show(null);
  }
}

final NotifierProviderFamily<
  DeckPerformanceModeNotifier,
  DeckPerformanceMode?,
  int
>
deckPerformanceModeProvider =
    NotifierProvider.family<
      DeckPerformanceModeNotifier,
      DeckPerformanceMode?,
      int
    >(DeckPerformanceModeNotifier.new);

/// True while the deck is really playing stems (live stems fall back to the dry
/// mix once the producer falls behind).
final ProviderFamily<bool, int> deckStemsAudibleProvider =
    Provider.family<bool, int>(
      (ref, deckId) =>
          ref.watch(engineUiProvider.select((s) => s.stemsAudibleFor(deckId))),
    );

final ProviderFamily<bool, int> deckStemsReadyProvider =
    Provider.family<bool, int>(
      (ref, deckId) =>
          ref.watch(engineUiProvider.select((s) => s.stemsReadyFor(deckId))),
    );

final ProviderFamily<bool, int> deckStemsLiveProvider =
    Provider.family<bool, int>(
      (ref, deckId) =>
          ref.watch(engineUiProvider.select((s) => s.stemsLiveFor(deckId))),
    );

final ProviderFamily<bool, int> deckStemsGeneratingProvider =
    Provider.family<bool, int>((ref, deckId) {
      final ready = ref.watch(deckStemsReadyProvider(deckId));
      if (ready) return false;
      final trackId = ref.watch(deckTrackIdProvider(deckId));
      if (trackId == null || trackId.isEmpty) return false;
      return ref.watch(stemGeneratingTrackIdsProvider).contains(trackId);
    });

final ProviderFamily<List<bool>, int> deckStemMuteProvider =
    Provider.family<List<bool>, int>(
      (ref, deckId) =>
          ref.watch(engineUiProvider.select((s) => s.stemMuteFor(deckId))),
    );

final ProviderFamily<int?, int> deckStemIsolateProvider =
    Provider.family<int?, int>(
      (ref, deckId) =>
          ref.watch(engineUiProvider.select((s) => s.stemIsolateFor(deckId))),
    );

final ProviderFamily<String?, int> deckActiveSamplerBankIdProvider =
    Provider.family<String?, int>(
      (ref, deckId) => ref.watch(
        engineUiProvider.select((s) => s.activeSamplerBankIdFor(deckId)),
      ),
    );

final ProviderFamily<List<SamplerSlotInfo>, int> deckSamplerSlotsProvider =
    Provider.family<List<SamplerSlotInfo>, int>(
      (ref, deckId) =>
          ref.watch(engineUiProvider.select((s) => s.samplerSlotsFor(deckId))),
    );

final ProviderFamily<double, int> deckSpeedProvider =
    Provider.family<double, int>(
      (ref, deckId) =>
          ref.watch(engineUiProvider.select((s) => s.speedFor(deckId))),
    );

final ProviderFamily<double, int> deckTempoRangeProvider =
    Provider.family<double, int>(
      (ref, deckId) =>
          ref.watch(engineUiProvider.select((s) => s.tempoRangeFor(deckId))),
    );

/// Actual playback ratio (`1.0` = unity), including a tempo-sync override.
///
/// Unlike `speed` × `tempoRange`, this stays correct when sync needs a ratio
/// outside the tempo fader's span.
final ProviderFamily<double, int> deckPlaybackRatioProvider =
    Provider.family<double, int>(
      (ref, deckId) =>
          ref.watch(engineUiProvider.select((s) => s.playbackRatioFor(deckId))),
    );

final ProviderFamily<bool, int> deckKeyLockProvider =
    Provider.family<bool, int>(
      (ref, deckId) =>
          ref.watch(engineUiProvider.select((s) => s.keyLockFor(deckId))),
    );

final ProviderFamily<double, int> deckKeyShiftProvider =
    Provider.family<double, int>(
      (ref, deckId) =>
          ref.watch(engineUiProvider.select((s) => s.keyShiftFor(deckId))),
    );

final ProviderFamily<int, int> deckKeyboardPageProvider =
    Provider.family<int, int>(
      (ref, deckId) =>
          ref.watch(engineUiProvider.select((s) => s.keyboardPageFor(deckId))),
    );

final ProviderFamily<int, int> deckKeyShiftPageProvider =
    Provider.family<int, int>(
      (ref, deckId) =>
          ref.watch(engineUiProvider.select((s) => s.keyShiftPageFor(deckId))),
    );

final ProviderFamily<int, int> deckKeyboardRootProvider =
    Provider.family<int, int>(
      (ref, deckId) =>
          ref.watch(engineUiProvider.select((s) => s.keyboardRootFor(deckId))),
    );

final ProviderFamily<SyncMode, int> deckSyncModeProvider =
    Provider.family<SyncMode, int>(
      (ref, deckId) =>
          ref.watch(engineUiProvider.select((s) => s.syncModeFor(deckId))),
    );

final ProviderFamily<bool, int> deckIsMasterProvider =
    Provider.family<bool, int>(
      (ref, deckId) =>
          ref.watch(engineUiProvider.select((s) => s.isMaster(deckId))),
    );

final ProviderFamily<bool, int> deckQuantizeProvider =
    Provider.family<bool, int>(
      (ref, deckId) =>
          ref.watch(engineUiProvider.select((s) => s.quantizeFor(deckId))),
    );

final ProviderFamily<bool, int> deckSlipEnabledProvider =
    Provider.family<bool, int>(
      (ref, deckId) =>
          ref.watch(engineUiProvider.select((s) => s.slipEnabledFor(deckId))),
    );

/// True while the deck's EQ knobs drive the stem EQ (track-info toggle).
final ProviderFamily<bool, int> deckStemEqEnabledProvider =
    Provider.family<bool, int>(
      (ref, deckId) =>
          ref.watch(engineUiProvider.select((s) => s.stemEqEnabledFor(deckId))),
    );

final ProviderFamily<int?, int> deckSlipShadowMsProvider =
    Provider.family<int?, int>(
      (ref, deckId) =>
          ref.watch(deckSlipShadowsProvider.select((m) => m[deckId])),
    );

final ProviderFamily<bool, int> deckJogTouchingProvider =
    Provider.family<bool, int>(
      (ref, deckId) =>
          ref.watch(engineUiProvider.select((s) => s.jogTouchingFor(deckId))),
    );

final ProviderFamily<LibraryTrackSummary?, int> deckLibraryTrackProvider =
    Provider.family<LibraryTrackSummary?, int>((ref, deckId) {
      final id = ref.watch(deckTrackIdProvider(deckId));
      if (id == null) {
        return null;
      }
      // Prefer the visible table, then other in-memory lists, then a tab-stable
      // getTrack fetch — libraryTableTracksProvider is empty on History and may
      // omit the loaded track on Drive.
      return libraryTrackById(
            ref.watch(libraryTableTracksProvider).asData?.value,
            id,
          ) ??
          libraryTrackById(
            ref.watch(collectionTracksProvider).asData?.value,
            id,
          ) ??
          libraryTrackById(
            ref.watch(driveResolvedByPathProvider).asData?.value.values,
            id,
          ) ??
          ref.watch(libraryTrackByIdProvider(id)).asData?.value;
    });

/// Playing-deck key used for harmonic library coloring (master deck, then any playing deck).
final harmonicReferenceKeyProvider = Provider<String?>((ref) {
  if (!ref.watch(engineRunningProvider)) {
    return null;
  }
  String? keyForDeck(int deckId) {
    if (!ref.watch(deckPlayingProvider(deckId))) {
      return null;
    }
    final key = ref.watch(deckLibraryTrackProvider(deckId))?.key?.trim();
    if (key == null || key.isEmpty) {
      return null;
    }
    return key;
  }

  final master = ref.watch(engineUiProvider.select((s) => s.masterDeck));
  return keyForDeck(master) ?? keyForDeck(0) ?? keyForDeck(1);
});

/// Tab-stable library row for a track id (survives History / Drive switches).
final FutureProviderFamily<LibraryTrackSummary?, String>
libraryTrackByIdProvider = FutureProvider.family<LibraryTrackSummary?, String>((
  ref,
  trackId,
) async {
  final transport = await ref.watch(libraryTransportProvider.future);
  return transport.getTrack(trackId: trackId);
});

/// Find [id] in [tracks]; used by [deckLibraryTrackProvider] and tests.
LibraryTrackSummary? libraryTrackById(
  Iterable<LibraryTrackSummary>? tracks,
  String id,
) {
  if (tracks == null) {
    return null;
  }
  for (final track in tracks) {
    if (track.id == id) {
      return track;
    }
  }
  return null;
}

final ProviderFamily<List<DeckHotCue>, int> deckHotCuesProvider =
    Provider.family<List<DeckHotCue>, int>((ref, deckId) {
      final trackId = ref.watch(deckTrackIdProvider(deckId));
      if (trackId == null) {
        return const [];
      }
      final rows = ref.watch(trackHotCuesProvider.select((m) => m[trackId]));
      if (rows == null) {
        return const [];
      }
      return [
        for (final row in rows)
          DeckHotCue(
            slot: row.slot,
            positionMs: row.positionMs,
            label: row.label,
          ),
      ];
    });

final ProviderFamily<LoopRegion?, int> deckActiveLoopProvider =
    Provider.family<LoopRegion?, int>(
      (ref, deckId) =>
          ref.watch(engineUiProvider.select((s) => s.activeLoopFor(deckId))),
    );

final ProviderFamily<int?, int> deckPendingLoopInMsProvider =
    Provider.family<int?, int>(
      (ref, deckId) => ref.watch(
        engineUiProvider.select((s) => s.pendingLoopInMsFor(deckId)),
      ),
    );

/// Main cue flag position for a deck (`null` when no cue is set).
final ProviderFamily<int?, int> deckCuePointMsProvider =
    Provider.family<int?, int>(
      (ref, deckId) =>
          ref.watch(engineUiProvider.select((s) => s.cuePointMsFor(deckId))),
    );

final ProviderFamily<List<SavedLoop>, int> deckSavedLoopsProvider =
    Provider.family<List<SavedLoop>, int>((ref, deckId) {
      final trackId = ref.watch(deckTrackIdProvider(deckId));
      if (trackId == null) {
        return const [];
      }
      return ref.watch(trackSavedLoopsProvider.select((m) => m[trackId])) ??
          const [];
    });

final ProviderFamily<MixerChannelUi, int> deckMixerChannelProvider =
    Provider.family<MixerChannelUi, int>(
      (ref, deckId) =>
          ref.watch(engineUiProvider.select((s) => s.channelFor(deckId))),
    );

final ProviderFamily<bool, int> deckFxRoutedProvider =
    Provider.family<bool, int>(
      (ref, deckId) => ref.watch(
        engineUiProvider.select((s) => s.channelFor(deckId).fxRouted),
      ),
    );

final fxSlotsProvider = Provider<List<bus.FxSlotState>>(
  (ref) => ref.watch(engineUiProvider.select((s) => s.fxSlots)),
);

final ProviderFamily<DeckLevels, int> deckLevelsProvider =
    Provider.family<DeckLevels, int>(
      (ref, deckId) => ref.watch(
        engineDeckLevelsProvider.select(
          (levels) => levels[deckId] ?? zeroDeckLevels,
        ),
      ),
    );

final masterLevelsProvider = Provider<DeckLevels>(
  (ref) => ref.watch(engineMasterLevelsProvider),
);

final crossfaderProvider = Provider<double>(
  (ref) => ref.watch(engineUiProvider.select((s) => s.crossfader)),
);

final masterVolumeProvider = Provider<double>(
  (ref) => ref.watch(engineUiProvider.select((s) => s.masterVolume)),
);

final cueVolumeProvider = Provider<double>(
  (ref) => ref.watch(engineUiProvider.select((s) => s.cueVolume)),
);

final cueMixProvider = Provider<double>(
  (ref) => ref.watch(engineUiProvider.select((s) => s.cueMix)),
);

final masterCueProvider = Provider<bool>(
  (ref) => ref.watch(engineUiProvider.select((s) => s.masterCue)),
);

/// Starts once on a host with an audio output (desktop and Android). Widget
/// tests set [debugOverrideDesktopWindow] false so this stays null and skips
/// native audio; web has no engine at all.
final engineTransportProvider = FutureProvider<EngineTransport?>((ref) async {
  if (!supportsAudioEngine) {
    return null;
  }
  final library = await ref.watch(libraryTransportProvider.future);
  try {
    final bus = await ref.watch(busTransportProvider.future);
    final engine = await EngineTransport.start(
      bus: bus,
      libraryTransport: library,
    );
    ref.keepAlive();
    ref.read(engineUiProvider.notifier).setRunning(true);
    return engine;
  } catch (e, st) {
    // No audio is a degraded app, not a fatal one: exiting leaves the user with a
    // window that flashes once and a log they never see. Keep the UI up and say why.
    FlutterError.reportError(FlutterErrorDetails(exception: e, stack: st));
    ref.read(engineUiProvider.notifier).setRunning(false);
    ref
        .read(appNoticeProvider.notifier)
        .setError('Audio engine failed to start: $e');
    return null;
  }
});

/// Drive play/pause from an absolute desired state (never `!snapshot` after await).
Future<void> setDeckPlaying(WidgetRef ref, int deckId, bool playing) async {
  await _withOptimisticDeckBool(
    ref: ref,
    deckId: deckId,
    field: OptimisticField.playing,
    desired: playing,
    read: (snap) => snap.isPlaying(deckId),
    write: (ui, value) => ui.setPlaying(deckId, value),
    send: (engine) => sendDeckPlaying(
      deckId: deckId,
      playing: playing,
      play: engine.play,
      pause: engine.pause,
    ),
  );
}

/// Absolute play/pause dispatch — kept snapshot-free for dual-control races.
Future<void> sendDeckPlaying({
  required int deckId,
  required bool playing,
  required Future<void> Function({required int deckId}) play,
  required Future<void> Function({required int deckId}) pause,
}) async {
  if (playing) {
    await play(deckId: deckId);
  } else {
    await pause(deckId: deckId);
  }
}

/// Optimistic absolute cmd: mirror first, roll back if transport is missing
/// or the send fails — unless an intervening bus event invalidated our
/// generation (MIDI dual-control), including when it set the same value.
///
/// If ownership is lost while awaiting the transport, skip [send] so a stale
/// UI intent cannot override a newer absolute controller/engine state.
@visibleForTesting
Future<void> runOptimisticDeckValue<V extends Object, T extends Object>({
  required V previous,
  required V desired,
  required void Function(V value) write,
  required int Function() claim,
  required bool Function(int generation) stillOurs,
  required Future<T?> Function() resolveEngine,
  required Future<void> Function(T engine) send,
}) async {
  write(desired);
  final generation = claim();
  try {
    final engine = await resolveEngine();
    if (engine == null) {
      if (stillOurs(generation)) {
        write(previous);
      }
      return;
    }
    if (!stillOurs(generation)) {
      return;
    }
    await send(engine);
  } on Object {
    if (stillOurs(generation)) {
      write(previous);
    }
    rethrow;
  }
}

/// [runOptimisticDeckValue] for the bool deck toggles.
@visibleForTesting
Future<void> runOptimisticDeckBool<T extends Object>({
  required bool previous,
  required bool desired,
  required void Function(bool value) write,
  required int Function() claim,
  required bool Function(int generation) stillOurs,
  required Future<T?> Function() resolveEngine,
  required Future<void> Function(T engine) send,
}) => runOptimisticDeckValue<bool, T>(
  previous: previous,
  desired: desired,
  write: write,
  claim: claim,
  stillOurs: stillOurs,
  resolveEngine: resolveEngine,
  send: send,
);

Future<void> _withOptimisticDeckValue<V extends Object>({
  required WidgetRef ref,
  required int deckId,
  required OptimisticField field,
  required V desired,
  required V Function(EngineUiSnapshot snap) read,
  required void Function(EngineUi ui, V value) write,
  required Future<void> Function(EngineTransport engine) send,
}) async {
  final previous = read(ref.read(engineUiProvider));
  await runOptimisticDeckValue<V, EngineTransport>(
    previous: previous,
    desired: desired,
    write: (value) => write(ref.read(engineUiProvider.notifier), value),
    claim: () => ref
        .read(engineUiProvider.notifier)
        .claimOptimistic(field, deckId, base: previous),
    stillOurs: (generation) => ref
        .read(engineUiProvider.notifier)
        .isOptimisticCurrent(field, deckId, generation),
    resolveEngine: () => ref.read(engineTransportProvider.future),
    send: send,
  );
}

Future<void> _withOptimisticDeckBool({
  required WidgetRef ref,
  required int deckId,
  required OptimisticField field,
  required bool desired,
  required bool Function(EngineUiSnapshot snap) read,
  required void Function(EngineUi ui, bool value) write,
  required Future<void> Function(EngineTransport engine) send,
}) => _withOptimisticDeckValue<bool>(
  ref: ref,
  deckId: deckId,
  field: field,
  desired: desired,
  read: read,
  write: write,
  send: send,
);

Future<void> setDeckVolume(WidgetRef ref, int deckId, double volume) async {
  final engine = await ref.read(engineTransportProvider.future);
  await engine?.setVolume(deckId: deckId, volume: volume);
}

Future<void> setDeckEqBand(
  WidgetRef ref,
  int deckId,
  EqBand band,
  double gain,
) async {
  final engine = await ref.read(engineTransportProvider.future);
  await engine?.setEqBand(deckId: deckId, band: band, gain: gain);
}

Future<void> setDeckFilter(WidgetRef ref, int deckId, double filter) async {
  final engine = await ref.read(engineTransportProvider.future);
  await engine?.setFilter(deckId: deckId, filter: filter);
}

Future<void> setDeckFxRouted(WidgetRef ref, int deckId, bool routed) async {
  await _withOptimisticDeckBool(
    ref: ref,
    deckId: deckId,
    field: OptimisticField.fxRouted,
    desired: routed,
    read: (snap) => snap.channelFor(deckId).fxRouted,
    write: (ui, value) => ui.setFxRouted(deckId, value),
    send: (engine) => engine.setDeckFxRouted(deckId: deckId, routed: routed),
  );
}

Future<void> setFxUnitSlot(WidgetRef ref, int slot, FxKind kind) async {
  final engine = await ref.read(engineTransportProvider.future);
  await engine?.setFxUnitSlot(slot: slot, kind: kind);
}

Future<void> setFxUnitSlotEnabled(WidgetRef ref, int slot, bool enabled) async {
  // Shared unit: optimism is keyed by slot index rather than deck id.
  await _withOptimisticDeckBool(
    ref: ref,
    deckId: slot,
    field: OptimisticField.fxArmed,
    desired: enabled,
    read: (snap) => snap.fxSlots.length > slot && snap.fxSlots[slot].enabled,
    write: (ui, value) => ui.setFxUnitArmed(slot, value),
    send: (engine) => engine.setFxUnitSlotEnabled(slot: slot, enabled: enabled),
  );
}

/// Optimistic BEAT division step for the shared unit's [slot].
///
/// The target index is mirrored before the engine echo, so rapid ◀ ▶ taps
/// step the division instead of collapsing into the build-time index.
Future<void> setFxUnitDivision(WidgetRef ref, int slot, int index) async {
  final norm = fxDivisionNorm(index);
  await _withOptimisticDeckValue<int>(
    ref: ref,
    deckId: slot,
    field: OptimisticField.fxDivision,
    desired: index,
    read: (snap) => snap.fxSlots.length > slot
        ? fxDivisionIndexFrom(snap.fxSlots[slot].params)
        : index,
    write: (ui, value) => ui.setFxUnitDivisionNorm(slot, fxDivisionNorm(value)),
    send: (engine) => engine.setFxUnitParam(slot: slot, param: 0, value: norm),
  );
}

Future<void> setFxUnitWet(WidgetRef ref, int slot, double wet) async {
  final engine = await ref.read(engineTransportProvider.future);
  await engine?.setFxUnitWet(slot: slot, wet: wet);
}

Future<void> setDeckGainTrim(WidgetRef ref, int deckId, double gainTrim) async {
  final engine = await ref.read(engineTransportProvider.future);
  await engine?.setGainTrim(deckId: deckId, gainTrim: gainTrim);
}

Future<void> setDeckHeadphoneCue(
  WidgetRef ref,
  int deckId,
  bool enabled,
) async {
  final engine = await ref.read(engineTransportProvider.future);
  await engine?.setHeadphoneCue(deckId: deckId, enabled: enabled);
}

Future<void> setDeckCrossfaderAssign(
  WidgetRef ref,
  int deckId,
  CrossfaderAssign assignment,
) async {
  final engine = await ref.read(engineTransportProvider.future);
  await engine?.setCrossfaderAssign(deckId: deckId, assignment: assignment);
}

Future<void> setCrossfader(WidgetRef ref, double position) async {
  final engine = await ref.read(engineTransportProvider.future);
  await engine?.setCrossfader(position: position);
}

Future<void> setMasterVolume(WidgetRef ref, double volume) async {
  final engine = await ref.read(engineTransportProvider.future);
  await engine?.setMasterVolume(volume: volume);
}

Future<void> setCueVolume(WidgetRef ref, double volume) async {
  final engine = await ref.read(engineTransportProvider.future);
  await engine?.setCueVolume(volume: volume);
}

Future<void> setCueMix(WidgetRef ref, double mix) async {
  final engine = await ref.read(engineTransportProvider.future);
  await engine?.setCueMix(mix: mix);
}

Future<void> setMasterCue(WidgetRef ref, bool enabled) async {
  final engine = await ref.read(engineTransportProvider.future);
  await engine?.setMasterCue(enabled: enabled);
}

Future<void> seekDeck(WidgetRef ref, int deckId, int positionMs) async {
  final engine = await ref.read(engineTransportProvider.future);
  await engine?.seek(deckId: deckId, positionMs: positionMs);
}

Future<void> setDeckSpeed(WidgetRef ref, int deckId, double speed) async {
  final engine = await ref.read(engineTransportProvider.future);
  await engine?.setSpeed(deckId: deckId, speed: speed);
}

Future<void> setDeckTempoRange(
  WidgetRef ref,
  int deckId,
  double tempoRange,
) async {
  final engine = await ref.read(engineTransportProvider.future);
  await engine?.setTempoRange(deckId: deckId, tempoRange: tempoRange);
}

Future<void> setDeckKeyLock(WidgetRef ref, int deckId, bool enabled) async {
  await _withOptimisticDeckBool(
    ref: ref,
    deckId: deckId,
    field: OptimisticField.keyLock,
    desired: enabled,
    read: (snap) => snap.keyLockFor(deckId),
    write: (ui, value) => ui.setKeyLock(deckId, value),
    send: (engine) => engine.setKeyLock(deckId: deckId, enabled: enabled),
  );
}

Future<void> toggleDeckSync(
  WidgetRef ref,
  int deckId, {
  required bool beatSync,
}) async {
  final engine = await ref.read(engineTransportProvider.future);
  await engine?.toggleSync(deckId: deckId, beatSync: beatSync);
}

Future<void> setMasterDeck(WidgetRef ref, int deckId) async {
  final engine = await ref.read(engineTransportProvider.future);
  await engine?.setMasterDeck(deckId: deckId);
}

Future<void> setDeckQuantize(WidgetRef ref, int deckId, bool enabled) async {
  await _withOptimisticDeckBool(
    ref: ref,
    deckId: deckId,
    field: OptimisticField.quantize,
    desired: enabled,
    read: (snap) => snap.quantizeFor(deckId),
    write: (ui, value) => ui.setQuantize(deckId, value),
    send: (engine) => engine.setQuantize(deckId: deckId, enabled: enabled),
  );
}

Future<void> setDeckSlip(WidgetRef ref, int deckId, bool enabled) async {
  await _withOptimisticDeckBool(
    ref: ref,
    deckId: deckId,
    field: OptimisticField.slip,
    desired: enabled,
    read: (snap) => snap.slipEnabledFor(deckId),
    write: (ui, value) => ui.setSlipEnabled(deckId, value),
    send: (engine) => engine.setSlip(deckId: deckId, enabled: enabled),
  );
}

Future<void> setDeckStemEqEnabled(
  WidgetRef ref,
  int deckId,
  bool enabled,
) async {
  await _withOptimisticDeckBool(
    ref: ref,
    deckId: deckId,
    field: OptimisticField.stemEq,
    desired: enabled,
    read: (snap) => snap.stemEqEnabledFor(deckId),
    write: (ui, value) => ui.setStemEqEnabled(deckId, value),
    send: (engine) => engine.setStemEqEnabled(deckId: deckId, enabled: enabled),
  );
}

Future<void> jogTouch(WidgetRef ref, int deckId, bool touching) async {
  // Eager so paused jogTurn can nudge the playhead before DeckUpdated lands.
  ref.read(engineUiProvider.notifier).setJogTouching(deckId, touching);
  final engine = await ref.read(engineTransportProvider.future);
  await engine?.jogTouch(deckId: deckId, touching: touching);
}

Future<void> jogTurn(WidgetRef ref, int deckId, int delta) async {
  if (delta == 0) {
    return;
  }
  // Paused vinyl: playhead only moves in the audio callback, so Position can
  // lag. Nudge the UI playhead from ticks; engine Position corrects drift.
  if (!ref.read(deckPlayingProvider(deckId)) &&
      ref.read(deckJogTouchingProvider(deckId))) {
    final cur = ref.read(deckPositionMsProvider(deckId));
    ref
        .read(deckPlayheadsProvider.notifier)
        .put(deckId, cur + vinylTicksToDeltaMs(delta));
  }
  final engine = await ref.read(engineTransportProvider.future);
  await engine?.jogTurn(deckId: deckId, delta: delta);
}

Future<void> unloadDeck(WidgetRef ref, int deckId) async {
  final engine = await ref.read(engineTransportProvider.future);
  if (engine == null) {
    return;
  }
  await engine.unload(deckId: deckId);
  ref.read(engineUiProvider.notifier).clearDeck(deckId);
}
