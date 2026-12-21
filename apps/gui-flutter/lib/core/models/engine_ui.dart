import 'package:flutter/foundation.dart';
import 'package:gui_flutter/core/models/bus_event_payload.dart';
import 'package:gui_flutter/core/models/pad_modes.dart';
import 'package:gui_flutter/core/utils/tempo_format.dart';
import 'package:gui_flutter/src/rust/api/event_mirrors.dart' as bus;
import 'package:gui_flutter/src/rust/api/event_mirrors.dart'
    show
        CrossfaderAssign,
        FxSlotState,
        LoopRegion,
        PadMode,
        SamplerSlotInfo,
        SyncMode;
import 'package:gui_flutter/widgets/mixer/level_meter.dart';

@immutable
class MixerChannelUi {
  const new({
    this.volume = 1.0,
    this.eqLow = 0.5,
    this.eqMid = 0.5,
    this.eqHigh = 0.5,
    this.stemEqLow = 0.5,
    this.stemEqMid = 0.5,
    this.stemEqHigh = 0.5,
    this.filter = 0.5,
    this.gainTrim = 0.5,
    this.fxRouted = false,
    this.headphoneCue = false,
    this.crossfaderAssign = CrossfaderAssign.a,
  });

  /// Channel state from a full deck snapshot.
  factory fromDeckUpdate(bus.DeckUpdated update) {
    final stemEq = update.stemEq;
    final hasStemEq = stemEq.length == 3;
    return MixerChannelUi(
      volume: update.volume,
      eqLow: update.eq.low,
      eqMid: update.eq.mid,
      eqHigh: update.eq.high,
      stemEqLow: hasStemEq ? stemEq[0] : 0.5,
      stemEqMid: hasStemEq ? stemEq[1] : 0.5,
      stemEqHigh: hasStemEq ? stemEq[2] : 0.5,
      filter: update.filter,
      gainTrim: update.gainTrim,
      fxRouted: update.fxRouted,
      headphoneCue: update.headphoneCue,
      crossfaderAssign: update.crossfaderAssign,
    );
  }

  static const defaults = MixerChannelUi();

  final double volume;
  final double eqLow;
  final double eqMid;
  final double eqHigh;

  /// Stem EQ positions, shown instead of the channel EQ while the deck's stem
  /// EQ toggle is on and it is really playing stems.
  final double stemEqLow;
  final double stemEqMid;
  final double stemEqHigh;

  final double filter;
  final double gainTrim;
  final bool fxRouted;
  final bool headphoneCue;
  final CrossfaderAssign crossfaderAssign;

  /// Optimistic write for the FX routing switch (engine evts supersede it).
  MixerChannelUi withFxRouted(bool value) => MixerChannelUi(
    volume: volume,
    eqLow: eqLow,
    eqMid: eqMid,
    eqHigh: eqHigh,
    stemEqLow: stemEqLow,
    stemEqMid: stemEqMid,
    stemEqHigh: stemEqHigh,
    filter: filter,
    gainTrim: gainTrim,
    fxRouted: value,
    headphoneCue: headphoneCue,
    crossfaderAssign: crossfaderAssign,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MixerChannelUi &&
          volume == other.volume &&
          eqLow == other.eqLow &&
          eqMid == other.eqMid &&
          eqHigh == other.eqHigh &&
          stemEqLow == other.stemEqLow &&
          stemEqMid == other.stemEqMid &&
          stemEqHigh == other.stemEqHigh &&
          filter == other.filter &&
          gainTrim == other.gainTrim &&
          fxRouted == other.fxRouted &&
          headphoneCue == other.headphoneCue &&
          crossfaderAssign == other.crossfaderAssign;

  @override
  int get hashCode => Object.hash(
    volume,
    eqLow,
    eqMid,
    eqHigh,
    stemEqLow,
    stemEqMid,
    stemEqHigh,
    filter,
    gainTrim,
    fxRouted,
    headphoneCue,
    crossfaderAssign,
  );
}

class EngineUiSnapshot {
  const new({
    required this.running,
    required this.trackPaths,
    this.playing = const {},
    this.channels = const {},
    this.levels = const {},
    this.masterLevels = zeroDeckLevels,
    this.crossfader = 0.5,
    this.trackIds = const {},
    this.durationMs = const {},
    this.speeds = const {},
    this.tempoRanges = const {},
    this.playbackRatios = const {},
    this.keyLocks = const {},
    this.keyShifts = const {},
    this.keyboardPages = const {},
    this.keyShiftPages = const {},
    this.keyboardRoots = const {},
    this.padModes = const {},
    this.stemsAudible = const {},
    this.stemsReady = const {},
    this.stemsLive = const {},
    this.stemMute = const {},
    this.stemIsolate = const {},
    this.stemEqEnabled = const {},
    this.syncModes = const {},
    this.activeLoops = const {},
    this.pendingLoopInMs = const {},
    this.cuePoints = const {},
    this.quantize = const {},
    this.slipEnabled = const {},
    this.jogTouching = const {},
    this.loudnessLufs = const {},
    this.autoGainDb = const {},
    this.activeSamplerBankIds = const {},
    this.samplerSlots = const {},
    this.fxSlots = const [],
    this.masterDeck = 0,
    this.masterVolume = 1.0,
    this.cueVolume = 1.0,
    this.cueMix = 0.5,
    this.masterCue = false,
  });

  static const empty = EngineUiSnapshot(running: false, trackPaths: {});

  final bool running;
  final Map<int, String> trackPaths;
  final Map<int, bool> playing;
  final Map<int, MixerChannelUi> channels;
  final Map<int, DeckLevels> levels;
  final DeckLevels masterLevels;
  final double crossfader;
  final double masterVolume;
  final double cueVolume;
  final double cueMix;
  final bool masterCue;
  final Map<int, String> trackIds;
  final Map<int, int> durationMs;
  final Map<int, double> speeds;
  final Map<int, double> tempoRanges;
  final Map<int, double> playbackRatios;
  final Map<int, bool> keyLocks;
  final Map<int, double> keyShifts;
  final Map<int, int> keyboardPages;
  final Map<int, int> keyShiftPages;
  final Map<int, int> keyboardRoots;
  final Map<int, PadMode> padModes;

  /// Per-deck: the deck is really playing stem audio (live stems fall back to
  /// the dry mix when the producer falls behind).
  final Map<int, bool> stemsAudible;
  final Map<int, bool> stemsReady;
  final Map<int, bool> stemsLive;
  final Map<int, List<bool>> stemMute;
  final Map<int, int> stemIsolate;
  final Map<int, SyncMode> syncModes;
  final Map<int, LoopRegion> activeLoops;
  final Map<int, int> pendingLoopInMs;

  /// Per-deck main cue position in milliseconds (the track cue the deck holds).
  final Map<int, int> cuePoints;
  final Map<int, bool> quantize;
  final Map<int, bool> slipEnabled;

  /// Per-deck: the EQ knobs drive the stem EQ (track-info toggle).
  final Map<int, bool> stemEqEnabled;
  final Map<int, bool> jogTouching;
  final Map<int, double> loudnessLufs;
  final Map<int, double> autoGainDb;
  final Map<int, String> activeSamplerBankIds;
  final Map<int, List<SamplerSlotInfo>> samplerSlots;
  final List<FxSlotState> fxSlots;
  final int masterDeck;

  String? trackPathFor(int deckId) => trackPaths[deckId];

  bool isPlaying(int deckId) => playing[deckId] ?? false;

  String? trackIdFor(int deckId) => trackIds[deckId];

  int? durationMsFor(int deckId) => durationMs[deckId];

  double speedFor(int deckId) => speeds[deckId] ?? 0.5;

  double tempoRangeFor(int deckId) => tempoRanges[deckId] ?? kDefaultTempoRange;

  /// Actual playback ratio (`1.0` = unity), including a tempo-sync override.
  double playbackRatioFor(int deckId) => playbackRatios[deckId] ?? 1.0;

  bool keyLockFor(int deckId) => keyLocks[deckId] ?? false;

  double keyShiftFor(int deckId) => keyShifts[deckId] ?? 0.0;

  int keyboardPageFor(int deckId) => keyboardPages[deckId] ?? kDefaultPitchPage;

  int keyShiftPageFor(int deckId) => keyShiftPages[deckId] ?? kDefaultPitchPage;

  int keyboardRootFor(int deckId) => keyboardRoots[deckId] ?? 0;

  PadMode padModeFor(int deckId) => padModes[deckId] ?? PadMode.hotCue;

  bool stemsAudibleFor(int deckId) => stemsAudible[deckId] ?? false;

  bool stemsReadyFor(int deckId) => stemsReady[deckId] ?? false;

  bool stemsLiveFor(int deckId) => stemsLive[deckId] ?? false;

  List<bool> stemMuteFor(int deckId) =>
      stemMute[deckId] ?? const [false, false, false, false];

  int? stemIsolateFor(int deckId) => stemIsolate[deckId];

  SyncMode syncModeFor(int deckId) => syncModes[deckId] ?? SyncMode.off;

  LoopRegion? activeLoopFor(int deckId) => activeLoops[deckId];

  int? pendingLoopInMsFor(int deckId) => pendingLoopInMs[deckId];

  int? cuePointMsFor(int deckId) => cuePoints[deckId];

  bool quantizeFor(int deckId) => quantize[deckId] ?? true;

  bool slipEnabledFor(int deckId) => slipEnabled[deckId] ?? false;

  bool stemEqEnabledFor(int deckId) => stemEqEnabled[deckId] ?? false;

  bool jogTouchingFor(int deckId) => jogTouching[deckId] ?? false;

  double? loudnessLufsFor(int deckId) => loudnessLufs[deckId];

  double autoGainDbFor(int deckId) => autoGainDb[deckId] ?? 0;

  String? activeSamplerBankIdFor(int deckId) => activeSamplerBankIds[deckId];

  List<SamplerSlotInfo> samplerSlotsFor(int deckId) =>
      samplerSlots[deckId] ?? const [];

  bool isMaster(int deckId) => masterDeck == deckId;

  MixerChannelUi channelFor(int deckId) =>
      channels[deckId] ?? MixerChannelUi.defaults;

  DeckLevels levelsFor(int deckId) => levels[deckId] ?? zeroDeckLevels;

  EngineUiSnapshot copyWith({
    bool? running,
    Map<int, String>? trackPaths,
    Map<int, bool>? playing,
    Map<int, MixerChannelUi>? channels,
    Map<int, DeckLevels>? levels,
    DeckLevels? masterLevels,
    double? crossfader,
    Map<int, String>? trackIds,
    Map<int, int>? durationMs,
    Map<int, double>? speeds,
    Map<int, double>? tempoRanges,
    Map<int, double>? playbackRatios,
    Map<int, bool>? keyLocks,
    Map<int, double>? keyShifts,
    Map<int, int>? keyboardPages,
    Map<int, int>? keyShiftPages,
    Map<int, int>? keyboardRoots,
    Map<int, PadMode>? padModes,
    Map<int, bool>? stemsAudible,
    Map<int, bool>? stemsReady,
    Map<int, bool>? stemsLive,
    Map<int, List<bool>>? stemMute,
    Map<int, int>? stemIsolate,
    Map<int, SyncMode>? syncModes,
    Map<int, LoopRegion>? activeLoops,
    Map<int, int>? pendingLoopInMs,
    Map<int, int>? cuePoints,
    Map<int, bool>? quantize,
    Map<int, bool>? slipEnabled,
    Map<int, bool>? stemEqEnabled,
    Map<int, bool>? jogTouching,
    Map<int, double>? loudnessLufs,
    Map<int, double>? autoGainDb,
    Map<int, String>? activeSamplerBankIds,
    Map<int, List<SamplerSlotInfo>>? samplerSlots,
    List<FxSlotState>? fxSlots,
    int? masterDeck,
    double? masterVolume,
    double? cueVolume,
    double? cueMix,
    bool? masterCue,
  }) => EngineUiSnapshot(
    running: running ?? this.running,
    trackPaths: trackPaths ?? this.trackPaths,
    playing: playing ?? this.playing,
    channels: channels ?? this.channels,
    levels: levels ?? this.levels,
    masterLevels: masterLevels ?? this.masterLevels,
    crossfader: crossfader ?? this.crossfader,
    trackIds: trackIds ?? this.trackIds,
    durationMs: durationMs ?? this.durationMs,
    speeds: speeds ?? this.speeds,
    tempoRanges: tempoRanges ?? this.tempoRanges,
    playbackRatios: playbackRatios ?? this.playbackRatios,
    keyLocks: keyLocks ?? this.keyLocks,
    keyShifts: keyShifts ?? this.keyShifts,
    keyboardPages: keyboardPages ?? this.keyboardPages,
    keyShiftPages: keyShiftPages ?? this.keyShiftPages,
    keyboardRoots: keyboardRoots ?? this.keyboardRoots,
    padModes: padModes ?? this.padModes,
    stemsAudible: stemsAudible ?? this.stemsAudible,
    stemsReady: stemsReady ?? this.stemsReady,
    stemsLive: stemsLive ?? this.stemsLive,
    stemMute: stemMute ?? this.stemMute,
    stemIsolate: stemIsolate ?? this.stemIsolate,
    syncModes: syncModes ?? this.syncModes,
    activeLoops: activeLoops ?? this.activeLoops,
    pendingLoopInMs: pendingLoopInMs ?? this.pendingLoopInMs,
    cuePoints: cuePoints ?? this.cuePoints,
    quantize: quantize ?? this.quantize,
    slipEnabled: slipEnabled ?? this.slipEnabled,
    stemEqEnabled: stemEqEnabled ?? this.stemEqEnabled,
    jogTouching: jogTouching ?? this.jogTouching,
    loudnessLufs: loudnessLufs ?? this.loudnessLufs,
    autoGainDb: autoGainDb ?? this.autoGainDb,
    activeSamplerBankIds: activeSamplerBankIds ?? this.activeSamplerBankIds,
    samplerSlots: samplerSlots ?? this.samplerSlots,
    fxSlots: fxSlots ?? this.fxSlots,
    masterDeck: masterDeck ?? this.masterDeck,
    masterVolume: masterVolume ?? this.masterVolume,
    cueVolume: cueVolume ?? this.cueVolume,
    cueMix: cueMix ?? this.cueMix,
    masterCue: masterCue ?? this.masterCue,
  );
}

/// Apply one bus event to the engine mirror.
///
/// `DeckUpdated` carries a complete deck snapshot, so it replaces that deck's
/// state outright — there are no per-field "was it authored" flags to consult.
EngineUiSnapshot applyEngineEvent(EngineUiSnapshot prev, bus.Event event) {
  if (event.deckUpdated case final update?) {
    return _applyDeckUpdate(prev, update);
  }
  if (event.deckLevels case final levels?) {
    return _applyDeckLevels(prev, levels);
  }
  if (event.engineSnapshot case final snapshot?) {
    return _applyEngineSnapshot(prev, snapshot);
  }
  return prev;
}

Map<int, T> _putMapValue<T>(
  Map<int, T> source,
  int id,
  T value, {
  bool Function(T current, T next)? equals,
}) {
  if (source.containsKey(id)) {
    final current = source[id] as T;
    if (equals != null ? equals(current, value) : current == value) {
      return source;
    }
  }
  return Map<int, T>.from(source)..[id] = value;
}

Map<int, T> _removeMapValue<T>(Map<int, T> source, int id) {
  if (!source.containsKey(id)) {
    return source;
  }
  return Map<int, T>.from(source)..remove(id);
}

EngineUiSnapshot _applyDeckUpdate(
  EngineUiSnapshot prev,
  bus.DeckUpdated update,
) {
  final id = update.deck;
  // A null duration is an unloaded deck: track identity and per-deck session
  // state go with it, exactly as the engine cleared them.
  final unloaded = update.durationMs == null;

  // A deck update carries every field, so most maps stay unchanged on a
  // single-control move (volume, tempo, EQ). Reuse them copy-on-write so a
  // busy fader does not allocate ~35 maps and notify selectors with fresh map
  // identities on every tick.
  var trackPaths = prev.trackPaths;
  var trackIds = prev.trackIds;
  var durationMs = prev.durationMs;
  var playing = _putMapValue(prev.playing, id, update.playing);
  var channels = _putMapValue(
    prev.channels,
    id,
    MixerChannelUi.fromDeckUpdate(update),
  );
  var speeds = _putMapValue(prev.speeds, id, update.speed);
  var tempoRanges = _putMapValue(prev.tempoRanges, id, update.tempoRange);
  var playbackRatios = _putMapValue(
    prev.playbackRatios,
    id,
    update.playbackRatio,
  );
  var keyLocks = _putMapValue(prev.keyLocks, id, update.keyLock);
  var keyShifts = prev.keyShifts;
  var keyboardPages = prev.keyboardPages;
  var keyShiftPages = prev.keyShiftPages;
  var keyboardRoots = prev.keyboardRoots;
  var padModes = _putMapValue(prev.padModes, id, update.padMode);
  var syncModes = _putMapValue(prev.syncModes, id, update.syncMode);
  var activeLoops = prev.activeLoops;
  var pendingLoopInMs = prev.pendingLoopInMs;
  var cuePoints = prev.cuePoints;
  var quantize = _putMapValue(prev.quantize, id, update.quantize);
  var slipEnabled = _putMapValue(prev.slipEnabled, id, update.slipEnabled);
  var stemEqEnabled = unloaded
      ? _removeMapValue(prev.stemEqEnabled, id)
      : _putMapValue(prev.stemEqEnabled, id, update.stemEqEnabled);
  var jogTouching = _putMapValue(prev.jogTouching, id, update.jogTouching);
  var loudnessLufs = prev.loudnessLufs;
  var autoGainDb = prev.autoGainDb;
  var activeSamplerBankIds = prev.activeSamplerBankIds;
  var samplerSlots = prev.samplerSlots;
  var stemsAudible = prev.stemsAudible;
  var stemsReady = prev.stemsReady;
  var stemsLive = prev.stemsLive;
  var stemMute = prev.stemMute;
  var stemIsolate = prev.stemIsolate;

  if (unloaded) {
    trackPaths = _removeMapValue(trackPaths, id);
    trackIds = _removeMapValue(trackIds, id);
    durationMs = _removeMapValue(durationMs, id);
    keyShifts = _removeMapValue(keyShifts, id);
    activeLoops = _removeMapValue(activeLoops, id);
    pendingLoopInMs = _removeMapValue(pendingLoopInMs, id);
    cuePoints = _removeMapValue(cuePoints, id);
    loudnessLufs = _removeMapValue(loudnessLufs, id);
    autoGainDb = _removeMapValue(autoGainDb, id);
    activeSamplerBankIds = _removeMapValue(activeSamplerBankIds, id);
    samplerSlots = _putMapValue(
      samplerSlots,
      id,
      const <SamplerSlotInfo>[],
      equals: listEquals,
    );
    stemsAudible = _removeMapValue(stemsAudible, id);
    stemsReady = _removeMapValue(stemsReady, id);
    stemsLive = _removeMapValue(stemsLive, id);
    stemMute = _removeMapValue(stemMute, id);
    stemIsolate = _removeMapValue(stemIsolate, id);
  } else {
    final path = update.track;
    if (path != null && path.isNotEmpty) {
      trackPaths = _putMapValue(trackPaths, id, path);
    }
    final trackId = update.trackId;
    if (trackId != null && trackId.isNotEmpty) {
      trackIds = _putMapValue(trackIds, id, trackId);
    }
    durationMs = _putMapValue(durationMs, id, update.durationMs!);
    keyShifts = _putMapValue(keyShifts, id, update.keyShift);
    keyboardPages = _putMapValue(keyboardPages, id, update.keyboardPage);
    keyShiftPages = _putMapValue(keyShiftPages, id, update.keyShiftPage);
    keyboardRoots = _putMapValue(keyboardRoots, id, update.keyboardRootHotCue);
    final loop = update.activeLoop;
    if (loop != null && loop.active) {
      activeLoops = _putMapValue(activeLoops, id, loop);
    } else {
      activeLoops = _removeMapValue(activeLoops, id);
    }
    final cuePoint = update.cuePointMs;
    if (cuePoint != null) {
      cuePoints = _putMapValue(cuePoints, id, cuePoint);
    } else {
      cuePoints = _removeMapValue(cuePoints, id);
    }
    final pending = update.pendingLoopInMs;
    if (pending != null) {
      pendingLoopInMs = _putMapValue(pendingLoopInMs, id, pending);
    } else {
      pendingLoopInMs = _removeMapValue(pendingLoopInMs, id);
    }
    if (update.loudnessLufs case final lufs?) {
      loudnessLufs = _putMapValue(loudnessLufs, id, lufs);
    }
    autoGainDb = _putMapValue(autoGainDb, id, update.autoGainDb);
    final bankId = update.activeSamplerBankId;
    if (bankId != null && bankId.isNotEmpty) {
      activeSamplerBankIds = _putMapValue(activeSamplerBankIds, id, bankId);
    }
    final currentSamplerSlots = samplerSlots[id];
    if (currentSamplerSlots == null ||
        !listEquals(currentSamplerSlots, update.samplerSlots)) {
      samplerSlots = _putMapValue(
        samplerSlots,
        id,
        List<SamplerSlotInfo>.from(update.samplerSlots),
      );
    }
    stemsAudible = _putMapValue(stemsAudible, id, update.stemsAudible);
    stemsReady = _putMapValue(stemsReady, id, update.stemsReady);
    stemsLive = _putMapValue(stemsLive, id, update.stemsLive);
    final mute = update.stemMute;
    final normalizedMute = mute.length == 4
        ? mute
        : const [false, false, false, false];
    final currentMute = stemMute[id];
    if (currentMute == null || !listEquals(currentMute, normalizedMute)) {
      stemMute = _putMapValue(
        stemMute,
        id,
        mute.length == 4 ? List<bool>.from(mute) : normalizedMute,
      );
    }
    final isolate = update.stemIsolate;
    if (isolate != null) {
      stemIsolate = _putMapValue(stemIsolate, id, isolate);
    } else {
      stemIsolate = _removeMapValue(stemIsolate, id);
    }
  }

  // The FX unit is shared across decks, so any deck's update carries it. Keep
  // the previous list when the payload is unchanged: `FxSlotState ==` compares
  // `params` by identity, so compare fields here.
  final publishedFx = update.fx;
  final fxSlots = _fxSlotsEqual(prev.fxSlots, publishedFx)
      ? prev.fxSlots
      : List<FxSlotState>.from(publishedFx);

  return prev.copyWith(
    trackPaths: trackPaths,
    trackIds: trackIds,
    durationMs: durationMs,
    playing: playing,
    channels: channels,
    speeds: speeds,
    tempoRanges: tempoRanges,
    playbackRatios: playbackRatios,
    keyLocks: keyLocks,
    keyShifts: keyShifts,
    keyboardPages: keyboardPages,
    keyShiftPages: keyShiftPages,
    keyboardRoots: keyboardRoots,
    padModes: padModes,
    syncModes: syncModes,
    activeLoops: activeLoops,
    pendingLoopInMs: pendingLoopInMs,
    cuePoints: cuePoints,
    quantize: quantize,
    slipEnabled: slipEnabled,
    stemEqEnabled: stemEqEnabled,
    jogTouching: jogTouching,
    loudnessLufs: loudnessLufs,
    autoGainDb: autoGainDb,
    activeSamplerBankIds: activeSamplerBankIds,
    samplerSlots: samplerSlots,
    stemsAudible: stemsAudible,
    stemsReady: stemsReady,
    stemsLive: stemsLive,
    stemMute: stemMute,
    stemIsolate: stemIsolate,
    fxSlots: fxSlots,
  );
}

EngineUiSnapshot _applyDeckLevels(
  EngineUiSnapshot prev,
  bus.DeckLevels levels,
) {
  final deck = levels.deck;
  // Holds are authored on every publish, including the engine's zero flush
  // when a deck or the master bus goes idle: apply them, do not 'keep' them.
  if (deck == null) {
    return prev.copyWith(
      masterLevels: DeckLevels(
        peakL: levels.peakL,
        peakR: levels.peakR,
        peakHoldL: levels.peakHoldL,
        peakHoldR: levels.peakHoldR,
      ),
    );
  }
  final nextLevels = Map<int, DeckLevels>.from(prev.levels);
  nextLevels[deck] = DeckLevels(
    peakL: levels.peakL,
    peakR: levels.peakR,
    peakHoldL: levels.peakHoldL,
    peakHoldR: levels.peakHoldR,
  );
  return prev.copyWith(levels: nextLevels);
}

/// Hydrate every deck and the mixer from one snapshot.
EngineUiSnapshot _applyEngineSnapshot(
  EngineUiSnapshot prev,
  bus.EngineSnapshot snapshot,
) {
  final status = snapshot.status;
  var next = prev.copyWith(
    running: status.running,
    crossfader: status.crossfader,
    masterVolume: status.masterVolume,
    cueVolume: status.cueVolume,
    cueMix: status.cueMix,
    masterCue: status.masterCue,
    masterDeck: status.masterDeck,
  );
  for (final deck in status.decks) {
    // The snapshot's decks are full deck snapshots too, so they go through the
    // same path as a live update; the deck's own id wins over the field.
    //
    // Sampler pad chrome is host UI state the engine snapshot cannot carry, so
    // keep what the mirror already has: wiping it here would clear every pad
    // label on any mixer change (a crossfader move publishes a snapshot). A
    // genuine clear still arrives as a host-stamped `DeckUpdated`.
    next = _applyDeckUpdate(
      next,
      _updateFromSnapshot(deck, samplerSlots: prev.samplerSlotsFor(deck.id)),
    );
  }
  return next;
}

/// Deck snapshot in the shape a live `DeckUpdated` carries.
///
/// Sampler pad chrome is not part of a deck snapshot; the caller passes what the
/// mirror should keep for that deck.
bus.DeckUpdated _updateFromSnapshot(
  bus.DeckSnapshot deck, {
  required List<SamplerSlotInfo> samplerSlots,
}) => bus.DeckUpdated(
  deck: deck.id,
  track: deck.track,
  trackId: deck.trackId,
  title: deck.title,
  artist: deck.artist,
  album: deck.album,
  isrc: deck.isrc,
  bpm: deck.bpm,
  key: deck.key,
  playing: deck.playing,
  crossfaderAssign: deck.crossfaderAssign,
  volume: deck.volume,
  speed: deck.speed,
  tempoRange: deck.tempoRange,
  playbackRatio: deck.playbackRatio,
  keyLock: deck.keyLock,
  keyShift: deck.keyShift,
  keyboardPage: deck.keyboardPage,
  keyShiftPage: deck.keyShiftPage,
  keyboardRootHotCue: deck.keyboardRootHotCue,
  eq: deck.eq,
  filter: deck.filter,
  gainTrim: deck.gainTrim,
  fxRouted: deck.fxRouted,
  fx: deck.fx,
  headphoneCue: deck.headphoneCue,
  syncMode: deck.syncMode,
  cuePointMs: deck.cuePointMs,
  quantize: deck.quantize,
  activeLoop: deck.activeLoop,
  pendingLoopInMs: deck.pendingLoopInMs,
  slipEnabled: deck.slipEnabled,
  stemEqEnabled: deck.stemEqEnabled,
  slipShadowPositionMs: deck.slipShadowPositionMs,
  padMode: deck.padMode,
  stemsAudible: deck.stemsAudible,
  stemsReady: deck.stemsReady,
  stemsLive: deck.stemsLive,
  stemMute: deck.stemMute,
  stemIsolate: deck.stemIsolate,
  stemEq: deck.stemEq,
  positionMs: deck.positionMs,
  durationMs: deck.durationMs,
  hotCues: deck.hotCues,
  savedLoops: deck.savedLoops,
  loudnessLufs: deck.loudnessLufs,
  autoGainDb: deck.autoGainDb,
  activeSamplerBankId: deck.activeSamplerBankId,
  topJogMode: deck.topJogMode,
  outerJogMode: deck.outerJogMode,
  jogTouching: deck.jogTouching,
  samplerSlots: samplerSlots,
);

/// Value comparison for published FX slots; see the `nextFxSlots` note above.
bool _fxSlotsEqual(List<FxSlotState> a, List<FxSlotState> b) {
  if (identical(a, b)) {
    return true;
  }
  if (a.length != b.length) {
    return false;
  }
  for (var index = 0; index < a.length; index++) {
    if (!_fxSlotEqual(a[index], b[index])) {
      return false;
    }
  }
  return true;
}

bool _fxSlotEqual(FxSlotState a, FxSlotState b) =>
    a.kind == b.kind &&
    a.enabled == b.enabled &&
    a.wet == b.wet &&
    listEquals(a.params, b.params);
