import 'package:flutter/foundation.dart';
import 'package:gui_flutter/core/utils/settings_defaults.dart';
import 'package:gui_flutter/src/rust/api/settings.dart';
import 'package:gui_flutter/widgets/mixer/layout/mixer_slot.dart';
import 'package:gui_flutter/widgets/mixer/mixer_strip.dart';

/// Where the waveform goes, in the terms the panes think in.
enum MixerLayoutKind {
  waveformTop,
  waveformBottom,
  centreHorizontal,
  centreVertical,
}

/// Everything the solver and the plan need from settings, as plain values.
///
/// The page solves the layout from this alone, so a settings change is one
/// comparison instead of a rebuild loop, and the solver stays testable without
/// a Riverpod container.
@immutable
class MixerLayoutConfig {
  const new({
    required this.kind,
    required this.numDecks,
    required this.showWaveform,
    required this.showMixer,
    required this.showCrossfader,
    required this.preferDockedLibrary,
    required this.mixerColumnWidth,
    required this.laneColumnWidth,
    this.narrowFourDecks = false,
  });

  // A named constructor would trip `unnecessary_type_name_in_constructor`,
  // which this app promotes to a warning, so the settings edge is a static
  // factory function instead.
  // ignore: prefer_constructors_over_static_methods
  static MixerLayoutConfig fromSettings(
    AppSettings settings, {
    double contentRowWidth = double.infinity,
  }) => fromLayout(
    waveformPosition: settings.waveformPosition,
    numDecks: settings.numDecks,
    showWaveform: settings.showWaveform,
    showMixer: settings.showMixer,
    showCrossfader: settings.showCrossfader,
    preferDockedLibrary: !settings.libraryDrawerEnabled,
    showMeters: showsDeckMeters(settings),
    mono: deckMetersMono(settings),
    contentRowWidth: contentRowWidth,
  );

  /// Builds the config from the layout-only settings fields, so the page can
  /// select narrow values without subscribing to unrelated settings.
  // ignore: prefer_constructors_over_static_methods
  static MixerLayoutConfig fromLayout({
    required WaveformPositionSetting waveformPosition,
    required int numDecks,
    required bool showWaveform,
    required bool showMixer,
    required bool showCrossfader,
    required bool preferDockedLibrary,
    required bool showMeters,
    required bool mono,
    required double contentRowWidth,
  }) {
    final fourDecks = numDecks == 4;
    final narrow = MixerPaneMetrics.usesNarrowFourDeckMixer(
      fourDecks: fourDecks,
      rowWidth: contentRowWidth,
    );
    final mixerWidth = MixerStrip.widthFor(
      fourDecks: fourDecks,
      meters: showMeters,
      mono: mono,
      narrow: narrow,
    );
    return MixerLayoutConfig(
      kind: switch (waveformPosition) {
        WaveformPositionSetting.top => MixerLayoutKind.waveformTop,
        WaveformPositionSetting.bottom => MixerLayoutKind.waveformBottom,
        WaveformPositionSetting.middleHorizontal =>
          MixerLayoutKind.centreHorizontal,
        WaveformPositionSetting.middleVertical =>
          MixerLayoutKind.centreVertical,
      },
      numDecks: numDecks,
      showWaveform: showWaveform,
      showMixer: showMixer,
      showCrossfader: showCrossfader,
      preferDockedLibrary: preferDockedLibrary,
      // There is no separate deck gutter: the centre pane is pinned to the
      // strip's own width.
      mixerColumnWidth: mixerWidth,
      laneColumnWidth: fourDecks
          ? MixerPaneMetrics.laneWidthFour
          : MixerPaneMetrics.laneWidthTwo,
      narrowFourDecks: narrow,
    );
  }

  /// Which waveform placement the deck row is asked for.
  final MixerLayoutKind kind;

  /// Active decks: 2 or 4.
  final int numDecks;

  /// Whether the deck waveforms are drawn at all.
  final bool showWaveform;

  /// Whether the mixer strip may take the centre column.
  final bool showMixer;

  /// Whether the crossfader sits under a waveform centre column.
  final bool showCrossfader;

  /// Whether a docked library is preferred; false keeps it in the drawer.
  final bool preferDockedLibrary;

  /// Centre column width when the mixer takes it.
  final double mixerColumnWidth;

  /// Centre column width when the waveform takes it.
  final double laneColumnWidth;

  /// Whether four decks use the narrow mixer column widths.
  final bool narrowFourDecks;

  bool get fourDecks => numDecks == 4;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MixerLayoutConfig &&
          other.kind == kind &&
          other.numDecks == numDecks &&
          other.showWaveform == showWaveform &&
          other.showMixer == showMixer &&
          other.showCrossfader == showCrossfader &&
          other.preferDockedLibrary == preferDockedLibrary &&
          other.mixerColumnWidth == mixerColumnWidth &&
          other.laneColumnWidth == laneColumnWidth &&
          other.narrowFourDecks == narrowFourDecks;

  @override
  int get hashCode => Object.hash(
    kind,
    numDecks,
    showWaveform,
    showMixer,
    showCrossfader,
    preferDockedLibrary,
    mixerColumnWidth,
    laneColumnWidth,
    narrowFourDecks,
  );
}
