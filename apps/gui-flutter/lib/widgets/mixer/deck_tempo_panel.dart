import 'package:flutter/widgets.dart';
import 'package:gui_flutter/core/models/bus_enums.dart';
import 'package:gui_flutter/core/models/pad_modes.dart';
import 'package:gui_flutter/core/theme/app_typography.dart';
import 'package:gui_flutter/core/theme/deck_accent.dart';
import 'package:gui_flutter/core/utils/tempo_format.dart';
import 'package:gui_flutter/widgets/mixer/fader_slider.dart';
import 'package:gui_flutter/widgets/mixer/layout/deck_layout.dart';
import 'package:gui_flutter/widgets/mixer/layout/mixer_slot.dart';
import 'package:gui_flutter/widgets/shell/app_tooltip.dart';
import 'package:gui_flutter/widgets/shell/m_tappable.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:skeletonizer/skeletonizer.dart';

/// Deck tempo controls: a full-height vertical rail on wide decks, or a
/// horizontal bar under the overview on narrow decks.
class DeckTempoPanel extends StatelessWidget {
  const new({
    required this.accent,
    required this.speed,
    required this.tempoRange,
    required this.syncMode,
    required this.isMaster,
    required this.onSpeedChange,
    required this.onTempoRangeChange,
    required this.onToggleSync,
    this.trackBpm,
    this.playbackRatio,
    this.loading = false,
    this.tempoRangeSteps = kTempoRangeSteps,
    this.enabled = true,
    this.layout = const DeckLayout(wide: true, tall: true),
    this.tempoOnRight = true,
    super.key,
  });

  final DeckAccent accent;
  final double speed;
  final double tempoRange;
  final SyncMode syncMode;
  final bool isMaster;
  final ValueChanged<double> onSpeedChange;
  final ValueChanged<double> onTempoRangeChange;
  final ValueChanged<bool> onToggleSync;

  /// Original track BPM when loaded; null → `—` and no live BPM scaling
  /// display source.
  final double? trackBpm;

  /// Actual playback ratio from the engine (`1.0` = unity). Authoritative when
  /// tempo sync needs a ratio outside [tempoRange]; null falls back to the
  /// fader.
  final double? playbackRatio;

  /// Skeletonize the BPM readout while a track is loading.
  final bool loading;

  final List<double> tempoRangeSteps;

  /// When false (engine not running), disable tempo controls.
  final bool enabled;

  /// The deck layout variant this panel was given.
  final DeckLayout layout;

  /// Whether the tempo control sits on the mixer side (right for A/C).
  final bool tempoOnRight;

  bool get _syncActive => syncMode != SyncMode.off;

  ({String tip, String description}) get _syncTooltip {
    if (isMaster) {
      return (
        tip: 'Sync',
        description: 'This deck is the tempo reference for synced decks.',
      );
    }
    return switch (syncMode) {
      SyncMode.off => (
        tip: 'Sync',
        description:
            "Match this deck's tempo to the reference. Shift+click for beat "
            'sync.',
      ),
      SyncMode.tempo => (
        tip: 'Tempo sync',
        description:
            'Tempo follows the reference. Click again to turn sync off.',
      ),
      SyncMode.beat => (
        tip: 'Beat sync',
        description:
            'Tempo and phase follow the reference. Click again to turn sync '
            'off.',
      ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final deckColor = deckInk(accent, theme.colors.brightness);
    final ratio = playbackRatio;
    final liveBpm = ratio == null
        ? effectiveBpm(trackBpm, speed, tempoRange)
        : effectiveBpmFromRatio(trackBpm, ratio);
    final pitchText = ratio == null
        ? formatPitchPercent(speed, tempoRange)
        : formatRatioPercent(ratio);
    final sliderValue = speedToPitchSlider(speed);
    final faderDisabled = _syncActive && !isMaster;
    final bpmText = loading ? '000.00' : formatBpm(liveBpm);
    final syncLabel = isMaster
        ? 'Sync'
        : switch (syncMode) {
            SyncMode.off => 'Sync',
            SyncMode.tempo => 'Tempo',
            SyncMode.beat => 'Beat',
          };
    final syncDisabled = loading || !enabled || isMaster;
    final syncOn = _syncActive && !isMaster && !loading;
    final (:tip, :description) = _syncTooltip;
    final syncButton = _SyncButton(
      label: syncLabel,
      on: syncOn,
      disabled: syncDisabled,
      tip: tip,
      description: description,
      onTap: syncDisabled ? null : () => onToggleSync(shiftKeyPressed()),
      onLongPress: syncDisabled ? null : () => onToggleSync(true),
    );
    final rangeButton = _RangeButton(
      label: formatTempoRange(tempoRange),
      enabled: enabled,
      onPress: enabled
          ? () =>
                onTempoRangeChange(nextTempoRange(tempoRange, tempoRangeSteps))
          : null,
    );
    final fader = FaderSlider(
      accent: accent,
      value: sliderValue,
      defaultValue: speedToPitchSlider(0.5),
      step: 0.05,
      showIndicator: false,
      showMarkers: true,
      centerNotch: true,
      disabled: faderDisabled || !enabled,
      semanticLabel: 'Tempo',
      onValueChange: (next) => onSpeedChange(pitchSliderToSpeed(next)),
    );

    if (layout.usesTempoRail) {
      return _buildRail(
        context,
        theme: theme,
        deckColor: deckColor,
        bpmText: bpmText,
        pitchText: pitchText,
        fader: fader,
        syncButton: syncButton,
        rangeButton: rangeButton,
      );
    }
    return _buildBar(
      context,
      theme: theme,
      deckColor: deckColor,
      bpmText: bpmText,
      pitchText: pitchText,
      fader: fader,
      syncButton: syncButton,
      rangeButton: rangeButton,
    );
  }

  Widget _buildRail(
    BuildContext context, {
    required MixarThemeData theme,
    required Color deckColor,
    required String bpmText,
    required String pitchText,
    required Widget fader,
    required Widget syncButton,
    required Widget rangeButton,
  }) {
    final railWidth = layout.tempoRailWidth;
    return SizedBox(
      width: railWidth,
      child: DecoratedBox(
        // Side rails only: the column is full-bleed from the waveform pane down
        // to the library divider.
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          border: Border(
            left: BorderSide(color: theme.colors.border),
            right: BorderSide(color: theme.colors.border),
          ),
        ),
        child: Column(
          crossAxisAlignment: .stretch,
          children: [
            const SizedBox(height: MixerPaneMetrics.deckTempoRailTopInset),
            SizedBox(
              height: MixerPaneMetrics.deckTempoReadoutHeight,
              child: Skeletonizer(
                enabled: loading,
                child: Center(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      bpmText,
                      textAlign: .center,
                      style: theme.typography.body.md.copyWith(
                        fontFamily: MixarFonts.notoSansMono,
                        fontSize: 18,
                        color: deckColor,
                        fontWeight: .w600,
                        height: 1,
                        fontFeatures: const [
                          FontFeature.tabularFigures(),
                          FontFeature.slashedZero(),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: MixerPaneMetrics.deckTempoLineGap),
            SizedBox(
              height: MixerPaneMetrics.deckTempoPitchHeight,
              child: Center(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    pitchText,
                    textAlign: .center,
                    style: theme.typography.body.sm.copyWith(
                      fontFamily: MixarFonts.notoSansMono,
                      fontSize: 12,
                      color: theme.colors.mutedForeground,
                      fontWeight: .w400,
                      height: 1,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: MixerPaneMetrics.deckTempoPitchSyncGap),
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: MixerPaneMetrics.deckTempoRailSideInset,
              ),
              child: SizedBox(
                height: MixerPaneMetrics.deckSyncButtonHeight,
                child: syncButton,
              ),
            ),
            const SizedBox(height: MixerPaneMetrics.deckTempoSyncFaderGap),
            Expanded(
              child: Center(
                child: SizedBox(
                  width: MixerPaneMetrics.deckTempoFaderWidth,
                  height: double.infinity,
                  child: fader,
                ),
              ),
            ),
            const SizedBox(height: MixerPaneMetrics.deckTempoFaderRangeGap),
            Center(
              child: SizedBox(
                width: MixerPaneMetrics.deckRangeRailWidth,
                height: MixerPaneMetrics.deckRangeRailHeight,
                child: rangeButton,
              ),
            ),
            const SizedBox(height: MixerPaneMetrics.deckTempoRangeBottomGap),
          ],
        ),
      ),
    );
  }

  Widget _buildBar(
    BuildContext context, {
    required MixarThemeData theme,
    required Color deckColor,
    required String bpmText,
    required String pitchText,
    required Widget fader,
    required Widget syncButton,
    required Widget rangeButton,
  }) {
    final mixerLeft = !tempoOnRight;
    final bpm = Semantics(
      label: '$bpmText BPM, pitch $pitchText',
      excludeSemantics: true,
      child: AppTooltip(
        tip: '$bpmText BPM · $pitchText',
        description: 'Pitch $pitchText',
        child: SizedBox(
          width: MixerPaneMetrics.deckSyncBarWidth,
          child: Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                bpmText,
                maxLines: 1,
                style: theme.typography.body.sm.copyWith(
                  fontFamily: MixarFonts.notoSansMono,
                  fontSize: 15,
                  color: deckColor,
                  fontWeight: .w600,
                  height: 1,
                  fontFeatures: const [
                    FontFeature.tabularFigures(),
                    FontFeature.slashedZero(),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    final horizontalFader = Expanded(
      child: SizedBox(
        height: MixerPaneMetrics.deckTempoBarFaderHeight,
        child: FaderSlider(
          orientation: FaderOrientation.horizontal,
          accent: accent,
          value: speedToPitchSlider(speed),
          defaultValue: speedToPitchSlider(0.5),
          step: 0.05,
          showIndicator: false,
          showMarkers: true,
          centerNotch: true,
          disabled: (_syncActive && !isMaster) || !enabled,
          semanticLabel: 'Tempo',
          onValueChange: (next) => onSpeedChange(pitchSliderToSpeed(next)),
        ),
      ),
    );
    final range = SizedBox(
      width: MixerPaneMetrics.deckRangeBarWidth,
      height: MixerPaneMetrics.deckSyncButtonHeight,
      child: rangeButton,
    );
    final sync = SizedBox(
      width: MixerPaneMetrics.deckSyncBarWidth,
      height: MixerPaneMetrics.deckSyncButtonHeight,
      child: syncButton,
    );

    final children = <Widget>[
      if (mixerLeft) ...[
        bpm,
        const SizedBox(width: MixerPaneMetrics.deckTempoBarGap),
        horizontalFader,
        const SizedBox(width: MixerPaneMetrics.deckTempoBarGap),
        range,
        const SizedBox(width: MixerPaneMetrics.deckTempoBarSyncGap),
        sync,
      ] else ...[
        sync,
        const SizedBox(width: MixerPaneMetrics.deckTempoBarSyncGap),
        range,
        const SizedBox(width: MixerPaneMetrics.deckTempoBarGap),
        horizontalFader,
        const SizedBox(width: MixerPaneMetrics.deckTempoBarGap),
        bpm,
      ],
    ];

    return SizedBox(
      height: layout.tempoBarHeight,
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: theme.colors.border)),
        ),
        child: Padding(
          padding: EdgeInsets.only(
            left: mixerLeft
                ? MixerPaneMetrics.deckTempoBarMixerPadding
                : MixerPaneMetrics.deckTempoBarOuterPadding,
            right: mixerLeft
                ? MixerPaneMetrics.deckTempoBarOuterPadding
                : MixerPaneMetrics.deckTempoBarMixerPadding,
          ),
          child: Row(children: children),
        ),
      ),
    );
  }
}

class _SyncButton extends StatelessWidget {
  const new({
    required this.label,
    required this.on,
    required this.disabled,
    required this.tip,
    required this.description,
    required this.onTap,
    required this.onLongPress,
  });

  final String label;
  final bool on;
  final bool disabled;
  final String tip;
  final String description;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final border = on
        ? null
        : Border.all(
            color: theme.colors.border,
            width: theme.style.borderWidth,
          );
    final fg = on ? theme.colors.primary : theme.colors.mutedForeground;
    return AppTooltip(
      tip: tip,
      description: description,
      child: MTappable(
        key: const ValueKey('tempo-sync-button'),
        onPress: onTap,
        onLongPress: onLongPress,
        selected: on,
        semanticsLabel: label,
        builder: (context, state) {
          final baseFill = on
              ? theme.colors.primaryTint
              : const Color(0x00000000);
          final fill = state.hovered || state.pressed
              ? Color.alphaBlend(theme.hoverWash, baseFill)
              : baseFill;
          final focused = state.focused && !state.disabled;
          final visualBorder = focused
              ? Border.all(
                  color: theme.colors.primary,
                  width: theme.style.borderWidth * 2,
                )
              : border;
          return Opacity(
            opacity: disabled || state.disabled
                ? theme.colors.disabledOpacity
                : 1,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: fill,
                border: visualBorder,
                borderRadius: theme.style.borderRadius.pill,
              ),
              child: Center(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: ExcludeSemantics(
                    child: Text(
                      label,
                      maxLines: 1,
                      style: theme.typography.body.sm.copyWith(
                        fontSize: 14,
                        fontWeight: .w600,
                        color: fg,
                        height: 1,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _RangeButton extends StatelessWidget {
  const new({
    required this.label,
    required this.enabled,
    required this.onPress,
  });

  final String label;
  final bool enabled;
  final VoidCallback? onPress;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return AppTooltip(
      tip: 'Tempo range',
      description: 'Pitch fader span. Click to cycle the max ±% range.',
      child: MTappable(
        key: const ValueKey('tempo-range-button'),
        onPress: onPress,
        semanticsLabel: 'Tempo range',
        builder: (context, state) {
          final focused = state.focused && !state.disabled;
          final fill = state.hovered || state.pressed || focused
              ? theme.hoverWash
              : const Color(0x00000000);
          final border = focused
              ? Border.all(
                  color: theme.colors.primary,
                  width: theme.style.borderWidth * 2,
                )
              : null;
          return Opacity(
            opacity: enabled ? 1 : theme.colors.disabledOpacity,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: fill,
                border: border,
                borderRadius: theme.style.borderRadius.pill,
              ),
              child: Center(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: ExcludeSemantics(
                    child: Text(
                      label,
                      maxLines: 1,
                      style: theme.typography.body.sm.copyWith(
                        fontSize: 14,
                        fontWeight: .w600,
                        color: theme.colors.mutedForeground,
                        height: 1,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
