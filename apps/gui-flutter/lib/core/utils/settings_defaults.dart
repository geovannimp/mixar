import 'dart:typed_data';

import 'package:gui_flutter/core/theme/mixar_accent.dart';
import 'package:gui_flutter/core/utils/desktop.dart';
import 'package:gui_flutter/core/utils/key_format.dart';
import 'package:gui_flutter/core/utils/tempo_format.dart';
import 'package:gui_flutter/core/utils/waveform_spectral_color.dart';
import 'package:gui_flutter/src/rust/api/event_mirrors.dart';
import 'package:gui_flutter/src/rust/api/settings.dart';

/// Built-in offline separation models (must match analyzer-stems).
const kStemModels = ['htdemucs_mixxx_v1', 'scnet_int8_v1'];
const kDefaultStemModel = 'htdemucs_mixxx_v1';

/// SCNet overlap choices offered in the UI; 75% is the quality default.
const kStemsScnetOverlaps = ['75', '50'];
const kDefaultStemsScnetOverlap = '75';

/// Canonical crossfader preset ids shipped today, in catalog order.
///
/// Mirrors `engine_core::curve_presets::available_presets()`; the Rust side
/// pins that list to `bus_api::CROSSFADER_CURVE_CYCLE`, and
/// `settings_defaults_test` pins this one to the same order. Reserved catalog
/// names (`full`, `slow_cut`, …) are intentionally absent: they cannot be
/// selected yet.
const kCrossfaderCurvePresets = <String>[
  'constant_power',
  'linear',
  'fast_cut',
];

WaveformDisplayMode waveformModeFromSettings(WaveformDisplayModeSetting mode) {
  return switch (mode) {
    WaveformDisplayModeSetting.rgb => WaveformDisplayMode.rgb,
    WaveformDisplayModeSetting.filtered => WaveformDisplayMode.filtered,
  };
}

KeyDisplayMode keyModeFromSettings(KeyDisplayModeSetting mode) {
  return switch (mode) {
    KeyDisplayModeSetting.musical => KeyDisplayMode.musical,
    KeyDisplayModeSetting.camelot => KeyDisplayMode.camelot,
  };
}

KeyColorMode keyColorModeFromSettings(KeyColorModeSetting mode) {
  return switch (mode) {
    KeyColorModeSetting.off => KeyColorMode.off,
    KeyColorModeSetting.absolute => KeyColorMode.absolute,
    KeyColorModeSetting.harmonic => KeyColorMode.harmonic,
  };
}

/// Settings palette → theme palette. Every shipped value maps 1:1; the teal
/// default is the website `--accent` hue.
MixarAccentPalette accentPaletteFromSettings(AccentPaletteSetting value) =>
    switch (value) {
      AccentPaletteSetting.teal => MixarAccentPalette.teal,
      AccentPaletteSetting.blue => MixarAccentPalette.blue,
      AccentPaletteSetting.violet => MixarAccentPalette.violet,
      AccentPaletteSetting.orange => MixarAccentPalette.orange,
      AccentPaletteSetting.pink => MixarAccentPalette.pink,
    };

/// Library list rows: one dense line, the two-line default, or a card grid.
///
/// `compact` and `comfortable` are sized for the dock; narrow layouts use the
/// larger metrics from [heightFor] and [artSizeFor].
enum LibraryRowDensity {
  compact(height: 48, artSize: 32),
  comfortable(height: 56, artSize: 40),
  cards(height: 64, artSize: 64);

  new({required this.height, required this.artSize});

  /// Dock height for this layout.
  final double height;

  /// Dock artwork size for this layout.
  final double artSize;

  bool get isCompact => this == LibraryRowDensity.compact;
  bool get isCards => this == LibraryRowDensity.cards;
  bool get isComfortable => this == LibraryRowDensity.comfortable;

  double heightFor({required bool narrow}) => switch (this) {
    LibraryRowDensity.compact => 48,
    LibraryRowDensity.comfortable => narrow ? 72 : 56,
    LibraryRowDensity.cards => 64,
  };

  double artSizeFor({required bool narrow}) => switch (this) {
    LibraryRowDensity.compact => 32,
    LibraryRowDensity.comfortable => narrow ? 48 : 40,
    LibraryRowDensity.cards => 64,
  };

  /// The other list layout (Compact <-> Comfortable); Cards falls back to
  /// Comfortable because the narrow and History toggles only offer two.
  LibraryRowDensity get other => switch (this) {
    LibraryRowDensity.compact => LibraryRowDensity.comfortable,
    LibraryRowDensity.comfortable => LibraryRowDensity.compact,
    LibraryRowDensity.cards => LibraryRowDensity.comfortable,
  };
}

/// Resolve [SelectStyleSetting.auto] from the host OS via [isDesktopWindow].
///
/// Never returns [SelectStyleSetting.auto].
SelectStyleSetting effectiveSelectStyle(SelectStyleSetting setting) {
  return switch (setting) {
    SelectStyleSetting.auto =>
      isDesktopWindow ? SelectStyleSetting.desktop : SelectStyleSetting.mobile,
    SelectStyleSetting.desktop => SelectStyleSetting.desktop,
    SelectStyleSetting.mobile => SelectStyleSetting.mobile,
  };
}

LibraryRowDensity libraryRowDensityFromSettings(
  LibraryRowDensitySetting setting,
) => switch (setting) {
  LibraryRowDensitySetting.compact => LibraryRowDensity.compact,
  LibraryRowDensitySetting.comfortable => LibraryRowDensity.comfortable,
  LibraryRowDensitySetting.cards => LibraryRowDensity.cards,
};

/// The layout a list actually renders: Cards is unavailable in narrow surfaces
/// and in History, so it falls back to Comfortable without discarding the
/// session choice.
LibraryRowDensity effectiveLibraryRowDensity(
  LibraryRowDensity density, {
  required bool cardsOffered,
}) => density == LibraryRowDensity.cards && !cardsOffered
    ? LibraryRowDensity.comfortable
    : density;

const kDefaultBufferSize = 512;
const kDefaultHistoryMinDeckVolume = 0.05;
const kDefaultTargetLufs = -18.0;
const kMinTargetLufs = -24.0;
const kMaxTargetLufs = -9.0;
const kDefaultVinylBrakeStopSecs = 0.5;

/// Cue-detection silence threshold (dBFS), mirroring the host clamp.
const kMinCueThresholdDb = -90.0;
const kMaxCueThresholdDb = -30.0;
const kDefaultCueThresholdDb = -60.0;
const kMinVinylBrakeStopSecs = 0.05;
const kMaxVinylBrakeStopSecs = 3.0;
const kVinylBrakeStopSecsStep = 0.05;

/// End-of-track warning: the switch in Settings → Deck gates it, this is the
/// window the slider offers once it is on.
const kDefaultTrackEndWarningEnabled = true;
const kDefaultTrackEndWarningSecs = 30;
const kMinTrackEndWarningSecs = 5;
const kMaxTrackEndWarningSecs = 60;
const kTrackEndWarningSecsStep = 5;

/// Device id for the synthetic “System default” routing token.
const defaultAudioDeviceId = 'default';

const kDefaultMasterBus = BusRouteSettings(
  deviceId: defaultAudioDeviceId,
  leftChannel: 1,
  rightChannel: 2,
  mode: BusChannelMode.stereo,
);

const kDefaultPreviewBus = BusRouteSettings(
  deviceId: defaultAudioDeviceId,
  leftChannel: 3,
  rightChannel: 4,
  mode: BusChannelMode.stereo,
);

/// Row fields a fresh install shows — today's layout: album/genre/length pills
/// under the title, rating/colour/BPM/key trailing. Must match the Rust
/// `default_library_row_fields`.
const kDefaultLibraryRowFields = <LibraryRowFieldSetting>[
  LibraryRowFieldSetting.album,
  LibraryRowFieldSetting.genre,
  LibraryRowFieldSetting.duration,
  LibraryRowFieldSetting.rating,
  LibraryRowFieldSetting.color,
  LibraryRowFieldSetting.bpm,
  LibraryRowFieldSetting.key,
];

AppSettings defaultAppSettings() {
  return AppSettings(
    bufferSize: kDefaultBufferSize,
    resamplerQuality: 'medium',
    masterBus: kDefaultMasterBus,
    previewEnabled: false,
    previewBus: kDefaultPreviewBus,
    analysisDuration: AnalysisDurationSetting.precise,
    libraryRowDensity: LibraryRowDensitySetting.comfortable,
    libraryRowFields: kDefaultLibraryRowFields,
    tagWriteBack: false,
    volumeNormalizerEnabled: true,
    targetLufs: kDefaultTargetLufs,
    samplerPlayMode: SamplerPlayModeSetting.oneshot,
    samplerStripRoute: SamplerStripRouteSettingFrb.before,
    numDecks: 2,
    deckDefaultSamplerBankId: [null, null],
    defaultTopJogMode: JogModeSetting.vinyl,
    defaultOuterJogMode: JogModeSetting.pitchBend,
    defaultTempoRange: kDefaultTempoRange,
    tempoRangeSteps: Float32List.fromList([0.06, 0.10, 0.16, 0.25]),
    defaultTempoCurve: 'linear',
    defaultFxLevelCurve: 'linear',
    defaultCrossfaderCurve: 'constant_power',
    crossfaderBehavior: const CrossfaderBehaviorSetting(
      disabled: false,
      hamster: false,
    ),
    curveLibrary: const CurveLibrarySpec(groups: [], sets: []),
    defaultKeyLock: false,
    vinylBrakePause: false,
    vinylBrakeStopSecs: kDefaultVinylBrakeStopSecs,
    trackEndWarning: kDefaultTrackEndWarningEnabled,
    trackEndWarningSecs: kDefaultTrackEndWarningSecs,
    autoCue: true,
    cueThresholdDb: kDefaultCueThresholdDb,
    faderStartEnabled: false,
    faderStartThresholdPct: 5,
    faderStartOnNonZero: FaderStartOnNonZeroSetting.play,
    faderStartOnZero: FaderStartOnZeroSetting.pauseAndCue,
    waveformDisplayMode: WaveformDisplayModeSetting.rgb,
    waveformGainEqShaping: true,
    keyDisplayMode: KeyDisplayModeSetting.musical,
    keyColorMode: KeyColorModeSetting.off,
    trustedControllerDeviceIds: const [],
    alwaysSwitchAudioDeviceIds: const [],
    historyEnabled: true,
    historySessionIdleMinutes: 5,
    historyMinPlaySeconds: 5,
    historyMinDeckVolume: kDefaultHistoryMinDeckVolume,
    showTooltips: true,
    mixerMeters: MixerMetersSetting.mono,
    selectStyle: SelectStyleSetting.auto,
    dimPlayedTracks: true,
    stemsFormat: 'opus',
    stemsModel: kDefaultStemModel,
    stemsScnetOverlap: kDefaultStemsScnetOverlap,
    realtimeStems: false,
    uiLanguage: UiLanguageSetting.system,
    theme: ThemeSetting.system,
    accentPalette: AccentPaletteSetting.teal,
    libraryDrawerEnabled: false,
    libraryDrawerSide: LibraryDrawerSideSetting.bottom,
    waveformPosition: WaveformPositionSetting.top,
    showWaveform: true,
    showMixer: true,
    showFxBar: true,
    showCrossfader: true,
    analyticsEnabled: false,
    onboardingCompleted: false,
  );
}

AppSettings normalizeAppSettings(AppSettings settings) {
  final target = settings.targetLufs.isFinite
      ? settings.targetLufs.clamp(kMinTargetLufs, kMaxTargetLufs)
      : kDefaultTargetLufs;
  final numDecks = settings.numDecks == 4 ? 4 : 2;
  final banks = List<String?>.from(settings.deckDefaultSamplerBankId);
  while (banks.length < numDecks) {
    banks.add(null);
  }
  if (banks.length > numDecks) {
    banks.removeRange(numDecks, banks.length);
  }
  return copyAppSettings(
    settings,
    targetLufs: target,
    numDecks: numDecks,
    trackEndWarningSecs: settings.trackEndWarningSecs.clamp(
      kMinTrackEndWarningSecs,
      kMaxTrackEndWarningSecs,
    ),
    cueThresholdDb: settings.cueThresholdDb.isFinite
        ? settings.cueThresholdDb.clamp(kMinCueThresholdDb, kMaxCueThresholdDb)
        : kDefaultCueThresholdDb,
    deckDefaultSamplerBankId: banks,
    masterBus: _normalizeBus(settings.masterBus),
    previewBus: _normalizeBus(settings.previewBus),
    stemsModel: kStemModels.contains(settings.stemsModel)
        ? settings.stemsModel
        : kDefaultStemModel,
    stemsScnetOverlap: kStemsScnetOverlaps.contains(settings.stemsScnetOverlap)
        ? settings.stemsScnetOverlap
        : kDefaultStemsScnetOverlap,
    libraryRowFields: _dedupeFields(settings.libraryRowFields),
  );
}

/// Keep the first occurrence of each field: the order is the row's priority,
/// and a duplicate would paint the same pill twice.
List<LibraryRowFieldSetting> _dedupeFields(
  List<LibraryRowFieldSetting> fields,
) {
  final seen = <LibraryRowFieldSetting>[];
  for (final field in fields) {
    if (!seen.contains(field)) {
      seen.add(field);
    }
  }
  return seen;
}

BusRouteSettings _normalizeBus(BusRouteSettings route) {
  final rate = route.sampleRate;
  return BusRouteSettings(
    deviceId: route.deviceId,
    leftChannel: route.leftChannel,
    rightChannel: route.rightChannel,
    mode: route.mode == BusChannelMode.mono
        ? BusChannelMode.mono
        : BusChannelMode.stereo,
    // `null` means "follow the device's mix rate"; a non-positive rate cannot
    // open a stream, so it falls back to that too.
    sampleRate: rate == null || rate <= 0 ? null : rate,
  );
}

/// Meter mode Settings → Layout asks for, with the default while the settings
/// are still loading.
MixerMetersSetting mixerMetersSetting(AppSettings? settings) =>
    settings?.mixerMeters ?? MixerMetersSetting.mono;

/// Whether the deck VU meters are drawn at all.
bool showsDeckMeters(AppSettings? settings) =>
    mixerMetersSetting(settings) != MixerMetersSetting.none;

/// Whether a deck draws one ladder (max of left/right) instead of two.
bool deckMetersMono(AppSettings? settings) =>
    mixerMetersSetting(settings) != MixerMetersSetting.stereo;

AppSettings copyAppSettings(
  AppSettings base, {
  int? bufferSize,
  String? resamplerQuality,
  BusRouteSettings? masterBus,
  bool? previewEnabled,
  BusRouteSettings? previewBus,
  AnalysisDurationSetting? analysisDuration,
  LibraryRowDensitySetting? libraryRowDensity,
  List<LibraryRowFieldSetting>? libraryRowFields,
  bool? tagWriteBack,
  bool? volumeNormalizerEnabled,
  double? targetLufs,
  SamplerPlayModeSetting? samplerPlayMode,
  SamplerStripRouteSettingFrb? samplerStripRoute,
  int? numDecks,
  List<String?>? deckDefaultSamplerBankId,
  JogModeSetting? defaultTopJogMode,
  JogModeSetting? defaultOuterJogMode,
  double? defaultTempoRange,
  Float32List? tempoRangeSteps,
  String? defaultTempoCurve,
  String? defaultFxLevelCurve,
  String? defaultCrossfaderCurve,
  CrossfaderBehaviorSetting? crossfaderBehavior,
  CurveLibrarySpec? curveLibrary,
  bool? defaultKeyLock,
  bool? vinylBrakePause,
  double? vinylBrakeStopSecs,
  bool? trackEndWarning,
  int? trackEndWarningSecs,
  bool? autoCue,
  double? cueThresholdDb,
  bool? faderStartEnabled,
  int? faderStartThresholdPct,
  FaderStartOnNonZeroSetting? faderStartOnNonZero,
  FaderStartOnZeroSetting? faderStartOnZero,
  WaveformDisplayModeSetting? waveformDisplayMode,
  bool? waveformGainEqShaping,
  KeyDisplayModeSetting? keyDisplayMode,
  KeyColorModeSetting? keyColorMode,
  List<String>? trustedControllerDeviceIds,
  List<String>? alwaysSwitchAudioDeviceIds,
  ControllerAudioOverride? controllerAudioOverride,
  bool clearControllerAudioOverride = false,
  bool? historyEnabled,
  int? historySessionIdleMinutes,
  int? historyMinPlaySeconds,
  double? historyMinDeckVolume,
  bool? showTooltips,
  MixerMetersSetting? mixerMeters,
  SelectStyleSetting? selectStyle,
  bool? dimPlayedTracks,
  String? stemsFormat,
  String? stemsModel,
  String? stemsScnetOverlap,
  bool? realtimeStems,
  UiLanguageSetting? uiLanguage,
  ThemeSetting? theme,
  AccentPaletteSetting? accentPalette,
  bool? libraryDrawerEnabled,
  LibraryDrawerSideSetting? libraryDrawerSide,
  WaveformPositionSetting? waveformPosition,
  bool? showWaveform,
  bool? showMixer,
  bool? showFxBar,
  bool? showCrossfader,
  bool? analyticsEnabled,
  bool? onboardingCompleted,
}) {
  return AppSettings(
    numDecks: numDecks ?? base.numDecks,
    bufferSize: bufferSize ?? base.bufferSize,
    resamplerQuality: resamplerQuality ?? base.resamplerQuality,
    masterBus: masterBus ?? base.masterBus,
    previewEnabled: previewEnabled ?? base.previewEnabled,
    previewBus: previewBus ?? base.previewBus,
    analysisDuration: analysisDuration ?? base.analysisDuration,
    libraryRowDensity: libraryRowDensity ?? base.libraryRowDensity,
    libraryRowFields: libraryRowFields ?? base.libraryRowFields,
    tagWriteBack: tagWriteBack ?? base.tagWriteBack,
    volumeNormalizerEnabled:
        volumeNormalizerEnabled ?? base.volumeNormalizerEnabled,
    targetLufs: targetLufs ?? base.targetLufs,
    samplerPlayMode: samplerPlayMode ?? base.samplerPlayMode,
    samplerStripRoute: samplerStripRoute ?? base.samplerStripRoute,
    deckDefaultSamplerBankId:
        deckDefaultSamplerBankId ?? base.deckDefaultSamplerBankId,
    defaultTopJogMode: defaultTopJogMode ?? base.defaultTopJogMode,
    defaultOuterJogMode: defaultOuterJogMode ?? base.defaultOuterJogMode,
    defaultTempoRange: defaultTempoRange ?? base.defaultTempoRange,
    tempoRangeSteps: tempoRangeSteps ?? base.tempoRangeSteps,
    defaultTempoCurve: defaultTempoCurve ?? base.defaultTempoCurve,
    defaultFxLevelCurve: defaultFxLevelCurve ?? base.defaultFxLevelCurve,
    defaultCrossfaderCurve:
        defaultCrossfaderCurve ?? base.defaultCrossfaderCurve,
    crossfaderBehavior: crossfaderBehavior ?? base.crossfaderBehavior,
    curveLibrary: curveLibrary ?? base.curveLibrary,
    defaultKeyLock: defaultKeyLock ?? base.defaultKeyLock,
    vinylBrakePause: vinylBrakePause ?? base.vinylBrakePause,
    vinylBrakeStopSecs: vinylBrakeStopSecs ?? base.vinylBrakeStopSecs,
    trackEndWarning: trackEndWarning ?? base.trackEndWarning,
    trackEndWarningSecs: trackEndWarningSecs ?? base.trackEndWarningSecs,
    autoCue: autoCue ?? base.autoCue,
    cueThresholdDb: cueThresholdDb ?? base.cueThresholdDb,
    faderStartEnabled: faderStartEnabled ?? base.faderStartEnabled,
    faderStartThresholdPct:
        faderStartThresholdPct ?? base.faderStartThresholdPct,
    faderStartOnNonZero: faderStartOnNonZero ?? base.faderStartOnNonZero,
    faderStartOnZero: faderStartOnZero ?? base.faderStartOnZero,
    waveformDisplayMode: waveformDisplayMode ?? base.waveformDisplayMode,
    waveformGainEqShaping: waveformGainEqShaping ?? base.waveformGainEqShaping,
    keyDisplayMode: keyDisplayMode ?? base.keyDisplayMode,
    keyColorMode: keyColorMode ?? base.keyColorMode,
    trustedControllerDeviceIds:
        trustedControllerDeviceIds ?? base.trustedControllerDeviceIds,
    alwaysSwitchAudioDeviceIds:
        alwaysSwitchAudioDeviceIds ?? base.alwaysSwitchAudioDeviceIds,
    controllerAudioOverride: clearControllerAudioOverride
        ? null
        : controllerAudioOverride ?? base.controllerAudioOverride,
    historyEnabled: historyEnabled ?? base.historyEnabled,
    historySessionIdleMinutes:
        historySessionIdleMinutes ?? base.historySessionIdleMinutes,
    historyMinPlaySeconds: historyMinPlaySeconds ?? base.historyMinPlaySeconds,
    historyMinDeckVolume: historyMinDeckVolume ?? base.historyMinDeckVolume,
    showTooltips: showTooltips ?? base.showTooltips,
    mixerMeters: mixerMeters ?? base.mixerMeters,
    selectStyle: selectStyle ?? base.selectStyle,
    dimPlayedTracks: dimPlayedTracks ?? base.dimPlayedTracks,
    stemsFormat: stemsFormat ?? base.stemsFormat,
    stemsModel: stemsModel ?? base.stemsModel,
    stemsScnetOverlap: stemsScnetOverlap ?? base.stemsScnetOverlap,
    realtimeStems: realtimeStems ?? base.realtimeStems,
    uiLanguage: uiLanguage ?? base.uiLanguage,
    theme: theme ?? base.theme,
    accentPalette: accentPalette ?? base.accentPalette,
    libraryDrawerEnabled: libraryDrawerEnabled ?? base.libraryDrawerEnabled,
    libraryDrawerSide: libraryDrawerSide ?? base.libraryDrawerSide,
    waveformPosition: waveformPosition ?? base.waveformPosition,
    showWaveform: showWaveform ?? base.showWaveform,
    showMixer: showMixer ?? base.showMixer,
    showFxBar: showFxBar ?? base.showFxBar,
    showCrossfader: showCrossfader ?? base.showCrossfader,
    analyticsEnabled: analyticsEnabled ?? base.analyticsEnabled,
    onboardingCompleted: onboardingCompleted ?? base.onboardingCompleted,
  );
}

/// Value equality for dirty checks. Generated `AppSettings.==` uses collection
/// identity for lists / `Float32List`.
bool appSettingsDirty(AppSettings draft, AppSettings baseline) {
  if (identical(draft, baseline)) {
    return false;
  }
  return draft.numDecks != baseline.numDecks ||
      draft.bufferSize != baseline.bufferSize ||
      draft.resamplerQuality != baseline.resamplerQuality ||
      draft.masterBus != baseline.masterBus ||
      draft.previewEnabled != baseline.previewEnabled ||
      draft.previewBus != baseline.previewBus ||
      draft.analysisDuration != baseline.analysisDuration ||
      draft.volumeNormalizerEnabled != baseline.volumeNormalizerEnabled ||
      draft.targetLufs != baseline.targetLufs ||
      draft.samplerPlayMode != baseline.samplerPlayMode ||
      draft.samplerStripRoute != baseline.samplerStripRoute ||
      draft.defaultTopJogMode != baseline.defaultTopJogMode ||
      draft.defaultOuterJogMode != baseline.defaultOuterJogMode ||
      draft.defaultTempoRange != baseline.defaultTempoRange ||
      draft.defaultTempoCurve != baseline.defaultTempoCurve ||
      draft.defaultFxLevelCurve != baseline.defaultFxLevelCurve ||
      draft.defaultCrossfaderCurve != baseline.defaultCrossfaderCurve ||
      draft.crossfaderBehavior != baseline.crossfaderBehavior ||
      !_sameCurveLibrary(draft.curveLibrary, baseline.curveLibrary) ||
      draft.defaultKeyLock != baseline.defaultKeyLock ||
      draft.vinylBrakePause != baseline.vinylBrakePause ||
      !_sameDuration(draft.vinylBrakeStopSecs, baseline.vinylBrakeStopSecs) ||
      draft.trackEndWarning != baseline.trackEndWarning ||
      draft.trackEndWarningSecs != baseline.trackEndWarningSecs ||
      draft.autoCue != baseline.autoCue ||
      draft.cueThresholdDb != baseline.cueThresholdDb ||
      draft.faderStartEnabled != baseline.faderStartEnabled ||
      draft.faderStartThresholdPct != baseline.faderStartThresholdPct ||
      draft.faderStartOnNonZero != baseline.faderStartOnNonZero ||
      draft.faderStartOnZero != baseline.faderStartOnZero ||
      draft.waveformDisplayMode != baseline.waveformDisplayMode ||
      draft.waveformGainEqShaping != baseline.waveformGainEqShaping ||
      draft.keyDisplayMode != baseline.keyDisplayMode ||
      draft.keyColorMode != baseline.keyColorMode ||
      draft.historyEnabled != baseline.historyEnabled ||
      draft.historySessionIdleMinutes != baseline.historySessionIdleMinutes ||
      draft.historyMinPlaySeconds != baseline.historyMinPlaySeconds ||
      draft.historyMinDeckVolume != baseline.historyMinDeckVolume ||
      draft.showTooltips != baseline.showTooltips ||
      draft.mixerMeters != baseline.mixerMeters ||
      draft.selectStyle != baseline.selectStyle ||
      draft.dimPlayedTracks != baseline.dimPlayedTracks ||
      draft.stemsFormat != baseline.stemsFormat ||
      draft.stemsModel != baseline.stemsModel ||
      draft.stemsScnetOverlap != baseline.stemsScnetOverlap ||
      draft.realtimeStems != baseline.realtimeStems ||
      draft.uiLanguage != baseline.uiLanguage ||
      draft.theme != baseline.theme ||
      draft.accentPalette != baseline.accentPalette ||
      draft.libraryDrawerEnabled != baseline.libraryDrawerEnabled ||
      draft.libraryDrawerSide != baseline.libraryDrawerSide ||
      draft.waveformPosition != baseline.waveformPosition ||
      draft.showWaveform != baseline.showWaveform ||
      draft.showMixer != baseline.showMixer ||
      draft.showFxBar != baseline.showFxBar ||
      draft.showCrossfader != baseline.showCrossfader ||
      draft.analyticsEnabled != baseline.analyticsEnabled ||
      draft.onboardingCompleted != baseline.onboardingCompleted ||
      draft.libraryRowDensity != baseline.libraryRowDensity ||
      !_sameList(draft.libraryRowFields, baseline.libraryRowFields) ||
      draft.tagWriteBack != baseline.tagWriteBack ||
      !_sameList(
        draft.deckDefaultSamplerBankId,
        baseline.deckDefaultSamplerBankId,
      ) ||
      !_sameList(draft.tempoRangeSteps, baseline.tempoRangeSteps) ||
      !_sameList(
        draft.trustedControllerDeviceIds,
        baseline.trustedControllerDeviceIds,
      ) ||
      !_sameList(
        draft.alwaysSwitchAudioDeviceIds,
        baseline.alwaysSwitchAudioDeviceIds,
      ) ||
      draft.controllerAudioOverride != baseline.controllerAudioOverride;
}

/// Stop secs crosses the Rust f32 boundary, so the host baseline and a stepper
/// draft can describe the same displayed value with different doubles. Compare
/// on a tolerance far below the 0.05 step so a genuine change still reads dirty.
bool _sameDuration(double a, double b) => (a - b).abs() <= 1e-6;

bool _sameList<T>(List<T> a, List<T> b, [bool Function(T, T)? equals]) {
  if (identical(a, b)) {
    return true;
  }
  if (a.length != b.length) {
    return false;
  }
  final same = equals ?? (T left, T right) => left == right;
  for (var i = 0; i < a.length; i++) {
    if (!same(a[i], b[i])) {
      return false;
    }
  }
  return true;
}

/// Deep equality for the curve library.
///
/// The generated wire classes compare their nested lists by identity, so a
/// re-created but identical library would otherwise read as a settings change.
bool _sameCurveLibrary(CurveLibrarySpec a, CurveLibrarySpec b) {
  return identical(a, b) ||
      (_sameList(a.groups, b.groups, _sameCurveGroup) &&
          _sameList(a.sets, b.sets, _sameCurveSet));
}

bool _sameCurveGroup(CurveGroupSpec a, CurveGroupSpec b) {
  return identical(a, b) ||
      (a.id == b.id &&
          a.displayName == b.displayName &&
          _sameList(a.curves, b.curves, _sameCurveSpec));
}

bool _sameCurveSet(CurveSetSpec a, CurveSetSpec b) {
  return identical(a, b) ||
      (a.id == b.id &&
          a.displayName == b.displayName &&
          _sameList(
            a.members,
            b.members,
            (left, right) =>
                left.id == right.id && left.parameter == right.parameter,
          ));
}

bool _sameCurveSpec(CurveSpecSpec a, CurveSpecSpec b) {
  return identical(a, b) ||
      (_sameList(
            a.points,
            b.points,
            (left, right) => left.x == right.x && left.y == right.y,
          ) &&
          _sameList(
            a.segments,
            b.segments,
            (left, right) =>
                left.kind == right.kind &&
                left.rate == right.rate &&
                left.c1X == right.c1X &&
                left.c1Y == right.c1Y &&
                left.c2X == right.c2X &&
                left.c2Y == right.c2Y,
          ));
}
