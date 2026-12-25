import 'package:flutter/foundation.dart';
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
    this.narrowTwoDecks = false,
  });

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
    final kind = switch (waveformPosition) {
      WaveformPositionSetting.top => MixerLayoutKind.waveformTop,
      WaveformPositionSetting.bottom => MixerLayoutKind.waveformBottom,
      WaveformPositionSetting.middleHorizontal =>
        MixerLayoutKind.centreHorizontal,
      WaveformPositionSetting.middleVertical => MixerLayoutKind.centreVertical,
    };
    final laneWidth = fourDecks
        ? MixerPaneMetrics.laneWidthFour
        : MixerPaneMetrics.laneWidthTwo;
    final lanes =
        showWaveform &&
        (kind == MixerLayoutKind.centreHorizontal ||
            kind == MixerLayoutKind.centreVertical);
    final mixerCentre = !lanes && showMixer;
    final centerWidth = mixerCentre
        ? mixerWidth
        : lanes
        ? laneWidth
        : 0.0;
    final narrowTwoDecks =
        !fourDecks &&
        (contentRowWidth - centerWidth) / 2 < MixerPaneMetrics.deckWideMinWidth;
    return MixerLayoutConfig(
      kind: kind,
      numDecks: numDecks,
      showWaveform: showWaveform,
      showMixer: showMixer,
      showCrossfader: showCrossfader,
      preferDockedLibrary: preferDockedLibrary,
      // There is no separate deck gutter: the centre pane is pinned to the
      // strip's own width.
      mixerColumnWidth: mixerWidth,
      laneColumnWidth: laneWidth,
      narrowFourDecks: narrow,
      narrowTwoDecks: narrowTwoDecks,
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

  /// Whether a two-deck layout's decks are narrow (under 480px wide), so the
  /// crossfader matches the narrow 54px transport block.
  final bool narrowTwoDecks;

  bool get fourDecks => numDecks == 4;

  double get crossfaderHeight => MixerPaneMetrics.crossfaderHeight(
    fourDecks: fourDecks,
    narrow: narrowTwoDecks,
  );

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
          other.narrowFourDecks == narrowFourDecks &&
          other.narrowTwoDecks == narrowTwoDecks;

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
    narrowTwoDecks,
  );
}
