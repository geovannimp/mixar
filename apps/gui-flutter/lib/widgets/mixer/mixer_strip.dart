import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gui_flutter/core/models/bus_enums.dart';
import 'package:gui_flutter/core/models/engine_ui.dart';
import 'package:gui_flutter/core/theme/deck_accent.dart';
import 'package:gui_flutter/core/utils/settings_defaults.dart';
import 'package:gui_flutter/providers/mixer/engine_providers.dart';
import 'package:gui_flutter/providers/settings/settings_providers.dart';
import 'package:gui_flutter/src/rust/api/engine.dart';
import 'package:gui_flutter/widgets/mixer/crossfader_panel.dart';
import 'package:gui_flutter/widgets/mixer/fader_slider.dart';
import 'package:gui_flutter/widgets/mixer/layout/mixer_slot.dart';
import 'package:gui_flutter/widgets/mixer/level_meter.dart';
import 'package:gui_flutter/widgets/mixer/mixer_button.dart';
import 'package:gui_flutter/widgets/mixer/mixer_command.dart';
import 'package:gui_flutter/widgets/mixer/rotary_knob.dart';
import 'package:gui_flutter/widgets/shell/app_tooltip.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

export 'package:gui_flutter/widgets/mixer/crossfader_panel.dart';

/// Center mixer: Tauri `DeckMixer` layout wired to [EngineTransport].
class MixerStrip extends ConsumerWidget {
  const new({this.narrowFourDecks = false, this.crossfaderHeight, super.key});

  /// Whether four decks are using the narrow mixer column widths.
  final bool narrowFourDecks;

  /// Active deck transport-block height for the 2-deck crossfader, supplied
  /// by the layout plan. Null falls back to the wide 2-deck height.
  final double? crossfaderHeight;

  /// Vertical breathing room at the top of the mixer cell. The crossfader foot
  /// runs all the way to the cell's bottom edge.
  static const verticalInset = 8.0;

  /// The strip's own width, without any external gutter.
  static double widthFor({
    required bool fourDecks,
    required bool meters,
    bool mono = true,
    bool narrow = false,
  }) => MixerPaneMetrics.mixerWidth(
    fourDecks: fourDecks,
    meters: meters,
    mono: mono,
    narrow: narrow,
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = context.theme;
    final layout = ref.watch(
      appSettingsProvider.select((async) {
        final settings = async.value;
        return (
          showMeters: showsDeckMeters(settings),
          showCrossfader: settings?.showCrossfader ?? true,
          fourDecks: (settings?.numDecks ?? 2) == 4,
          mono: deckMetersMono(settings),
        );
      }),
    );
    final showMeters = layout.showMeters;
    final showCrossfader = layout.showCrossfader;
    final fourDecks = layout.fourDecks;
    final width = MixerStrip.widthFor(
      fourDecks: fourDecks,
      meters: showMeters,
      mono: layout.mono,
      narrow: narrowFourDecks,
    );
    return ColoredBox(
      color: theme.colors.secondary,
      child: Padding(
        padding: EdgeInsets.only(
          top: MixerStrip.verticalInset,
          // With no foot the column keeps the bottom breathing room; the
          // crossfader panel itself runs to the cell's bottom edge.
          bottom: showCrossfader ? 0 : MixerStrip.verticalInset,
        ),
        child: SizedBox(
          width: width,
          child: Column(
            children: [
              Expanded(
                child: _MixerChannels(
                  fourDecks: fourDecks,
                  showMeters: showMeters,
                  mono: layout.mono,
                  narrow: narrowFourDecks,
                ),
              ),
              if (showCrossfader)
                CrossfaderPanel(
                  showTopRule: false,
                  height:
                      crossfaderHeight ??
                      MixerPaneMetrics.crossfaderHeight(fourDecks: fourDecks),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MixerChannels extends ConsumerWidget {
  const new({
    required this.fourDecks,
    required this.showMeters,
    required this.mono,
    required this.narrow,
  });

  final bool fourDecks;
  final bool showMeters;
  final bool mono;
  final bool narrow;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final enabled = ref.watch(engineRunningProvider);
    final eqWidth = MixerPaneMetrics.eqColumnWidth(
      fourDecks: fourDecks,
      narrow: narrow,
    );
    final volumeWidth = MixerPaneMetrics.volumeColumnWidth(
      fourDecks: fourDecks,
      narrow: narrow,
    );

    Widget eq(int deckId) => SizedBox(
      key: ValueKey('mixer-eq-$deckId'),
      width: eqWidth,
      child: _EqColumn(
        deckId: deckId,
        accent: deckAccentFor(deckId)!,
        enabled: enabled,
      ),
    );

    Widget volume(int deckId) => SizedBox(
      key: ValueKey('mixer-volume-$deckId'),
      width: volumeWidth,
      child: _VolumeColumn(
        deckId: deckId,
        accent: deckAccentFor(deckId)!,
        enabled: enabled,
      ),
    );

    Widget meters(List<int> deckIds) => SizedBox(
      key: const ValueKey('mixer-meters'),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: MixerPaneMetrics.meterSideGap,
        ),
        child: _LevelMetersColumn(
          mono: mono,
          fourDecks: fourDecks,
          deckIds: deckIds,
        ),
      ),
    );

    if (!fourDecks) {
      return Row(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          eq(0),
          volume(0),
          if (showMeters)
            meters(const [0, 1])
          else
            const SizedBox(width: MixerPaneMetrics.noMeterGap),
          volume(1),
          eq(1),
        ],
      );
    }
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        eq(0),
        eq(1),
        volume(0),
        volume(1),
        if (showMeters)
          meters(const [0, 1, 2, 3])
        else
          const SizedBox(width: MixerPaneMetrics.noMeterGap),
        volume(2),
        volume(3),
        eq(2),
        eq(3),
      ],
    );
  }
}

class _EqColumn extends ConsumerWidget {
  const new({
    required this.deckId,
    required this.accent,
    required this.enabled,
  });

  final int deckId;
  final DeckAccent accent;
  final bool enabled;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = context.theme;
    final accentColor = deckInk(accent, theme.colors.brightness);
    final arcColor = theme.colors.brightness == Brightness.dark
        ? deckTone(accent).s900
        : deckTone(accent).s300;
    // Stem EQ on and the deck is really playing stems: the same three knobs
    // edit the stem EQ (VOC = vocals, B/O = bass + other, DRM = drums); the
    // engine routes SetEqBand to the stem EQ, so no extra send path is needed.
    // Otherwise the knobs stay on the channel EQ — same gate as the engine, so
    // live separation falling behind never shows stem labels over a dry mix.
    final stemsMode =
        ref.watch(deckStemEqEnabledProvider(deckId)) &&
        ref.watch(deckStemsAudibleProvider(deckId));
    Widget knob(_EqField field) => _EqKnob(
      deckId: deckId,
      field: field,
      stemsMode: stemsMode,
      accentColor: accentColor,
      arcColor: arcColor,
      enabled: enabled,
    );
    const gap = MixerPaneMetrics.knobPitch - MixerPaneMetrics.knobHeight;
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.topCenter,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          knob(_EqField.high),
          const SizedBox(height: gap),
          knob(_EqField.mid),
          const SizedBox(height: gap),
          knob(_EqField.low),
          const SizedBox(height: gap),
          knob(_EqField.filter),
        ],
      ),
    );
  }
}

enum _EqField { high, mid, low, filter }

/// One EQ/filter knob, watching only the field it edits.
class _EqKnob extends ConsumerWidget {
  const new({
    required this.deckId,
    required this.field,
    required this.stemsMode,
    required this.accentColor,
    required this.arcColor,
    required this.enabled,
  });

  final int deckId;
  final _EqField field;
  final bool stemsMode;
  final Color accentColor;
  final Color arcColor;
  final bool enabled;

  double _value(MixerChannelUi channel) => switch (field) {
    _EqField.high => stemsMode ? channel.stemEqHigh : channel.eqHigh,
    _EqField.mid => stemsMode ? channel.stemEqMid : channel.eqMid,
    _EqField.low => stemsMode ? channel.stemEqLow : channel.eqLow,
    _EqField.filter => channel.filter,
  };

  String get _label => switch (field) {
    _EqField.high => stemsMode ? 'VOC' : 'HI',
    _EqField.mid => stemsMode ? 'B/O' : 'MID',
    _EqField.low => stemsMode ? 'DRM' : 'LOW',
    _EqField.filter => 'FLT',
  };

  Future<void> _send(WidgetRef ref, double value) => switch (field) {
    _EqField.high => setDeckEqBand(ref, deckId, EqBand.high, value),
    _EqField.mid => setDeckEqBand(ref, deckId, EqBand.mid, value),
    _EqField.low => setDeckEqBand(ref, deckId, EqBand.low, value),
    _EqField.filter => setDeckFilter(ref, deckId, value),
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final value = ref.watch(deckMixerChannelProvider(deckId).select(_value));
    return RotaryKnob(
      label: _label,
      value: value,
      center: kControlNormCenter,
      accentColor: accentColor,
      ringColor: arcColor,
      disabled: !enabled,
      onValueChange: (next) {
        unawaited(runMixerCommand(context, () => _send(ref, next)));
      },
    );
  }
}

class _VolumeColumn extends StatelessWidget {
  const new({
    required this.deckId,
    required this.accent,
    required this.enabled,
  });

  final int deckId;
  final DeckAccent accent;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        _GainKnob(deckId: deckId, accent: accent, enabled: enabled),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(
              top: MixerPaneMetrics.gainToFaderGap,
              bottom: MixerPaneMetrics.faderToFooterGap,
            ),
            child: _VolumeFader(
              deckId: deckId,
              accent: accent,
              enabled: enabled,
            ),
          ),
        ),
        _VolumeCueFooter(deckId: deckId, enabled: enabled),
      ],
    );
  }
}

/// Gain knob watches only its own value, so a fader drag does not paint it.
class _GainKnob extends ConsumerWidget {
  const new({
    required this.deckId,
    required this.accent,
    required this.enabled,
  });

  final int deckId;
  final DeckAccent accent;
  final bool enabled;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = context.theme;
    final accentColor = deckInk(accent, theme.colors.brightness);
    final arcColor = theme.colors.brightness == Brightness.dark
        ? deckTone(accent).s900
        : deckTone(accent).s300;
    final gainTrim = ref.watch(
      deckMixerChannelProvider(deckId).select((c) => c.gainTrim),
    );
    return RotaryKnob(
      label: 'GAIN',
      value: gainTrim,
      center: kControlNormCenter,
      accentColor: accentColor,
      ringColor: arcColor,
      disabled: !enabled,
      onValueChange: (next) {
        unawaited(
          runMixerCommand(context, () => setDeckGainTrim(ref, deckId, next)),
        );
      },
    );
  }
}

/// Fader drags rebuild only this subtree.
class _VolumeFader extends ConsumerWidget {
  const new({
    required this.deckId,
    required this.accent,
    required this.enabled,
  });

  final int deckId;
  final DeckAccent accent;
  final bool enabled;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final volume = ref.watch(
      deckMixerChannelProvider(deckId).select((c) => c.volume),
    );
    return SizedBox.expand(
      child: FaderSlider(
        accent: accent,
        value: volume * 100,
        defaultValue: MixerChannelUi.defaults.volume * 100,
        semanticLabel: '${deckDisplayLabel(deckId)} volume',
        showMarkers: true,
        disabled: !enabled,
        onValueChange: (next) {
          unawaited(
            runMixerCommand(
              context,
              () => setDeckVolume(ref, deckId, next / 100),
            ),
          );
        },
      ),
    );
  }
}

class _VolumeCueFooter extends ConsumerWidget {
  const new({required this.deckId, required this.enabled});

  final int deckId;
  final bool enabled;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cue = ref.watch(
      deckMixerChannelProvider(deckId).select((c) => c.headphoneCue),
    );
    return _MixerCueFooter(
      cue: cue,
      disabled: !enabled,
      onCue: () {
        unawaited(
          runMixerCommand(
            context,
            () => setDeckHeadphoneCue(ref, deckId, !cue),
          ),
        );
      },
    );
  }
}

class _MixerCueFooter extends StatelessWidget {
  const new({required this.cue, required this.onCue, this.disabled = false});

  final bool cue;
  final VoidCallback onCue;
  final bool disabled;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final enabled = !disabled;
    final fg = cue && enabled
        ? theme.colors.cueOn
        : theme.colors.mutedForeground;
    return SizedBox(
      height: MixerPaneMetrics.columnFooterHeight,
      child: Center(
        child: Opacity(
          opacity: enabled ? 1 : theme.colors.disabledOpacity,
          child: AppTooltip(
            tip: 'Headphone cue',
            child: MixerButton.icon(
              variant: .ghost,
              selected: cue,
              backgroundColor: cue ? theme.colors.cueTint : null,
              semanticsLabel: 'Headphone cue',
              onPress: disabled ? null : onCue,
              child: Icon(LucideIcons.headphones, size: 18, color: fg),
            ),
          ),
        ),
      ),
    );
  }
}

/// VU ladders between faders. Mono/stereo comes from saved settings.
class _LevelMetersColumn extends ConsumerWidget {
  const new({
    required this.mono,
    required this.fourDecks,
    required this.deckIds,
  });

  final bool mono;
  final bool fourDecks;
  final List<int> deckIds;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = mono ? LevelMeterMode.mono : LevelMeterMode.stereo;
    final ladderWidth = MixerPaneMetrics.meterWidth(
      fourDecks: fourDecks,
      mono: mono,
    );
    final meterWidth = mono ? ladderWidth : ladderWidth * 2 + 1;
    return Column(
      children: [
        const ExcludeSemantics(
          child: SizedBox(height: MixerPaneMetrics.knobHeight),
        ),
        Expanded(
          child: Align(
            alignment: Alignment.bottomCenter,
            child: SizedBox(
              height: MixerPaneMetrics.meterHeight,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: MixerPaneMetrics.meterDeckGap,
                children: [
                  for (final deckId in deckIds)
                    SizedBox(
                      width: meterWidth,
                      child: RepaintBoundary(
                        child: _LiveLevelMeter(deckId: deckId, mode: mode),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(
          height:
              MixerPaneMetrics.columnFooterHeight +
              MixerPaneMetrics.faderToFooterGap,
        ),
      ],
    );
  }
}

class _LiveLevelMeter extends ConsumerWidget {
  const new({required this.deckId, required this.mode});

  final int deckId;
  final LevelMeterMode mode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final levels = ref.watch(deckLevelsProvider(deckId));
    return LevelMeter(levels: levels, mode: mode);
  }
}
