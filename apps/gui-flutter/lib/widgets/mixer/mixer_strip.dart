import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gui_flutter/core/models/bus_enums.dart';
import 'package:gui_flutter/core/models/engine_ui.dart';
import 'package:gui_flutter/core/theme/deck_accent.dart';
import 'package:gui_flutter/core/theme/mixar_button_style.dart';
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

/// Matches Forui `MixerButton(size: .sm)` desktop height used for cue / meter spacer.
const _columnFooterHeight = 32.0;

/// Tick half-span (gap + major) ≈ 16; grip 26 — keep fader ≥ this.
const _faderMinHitWidth = 36.0;

/// Open mixer width without center VU column (4×36 + 3×8).
const _mixerInnerWidthNoMeters = 168.0;

/// Open mixer width with center VU column (5 columns + 4×8).
const _mixerInnerWidthWithMeters = 212.0;
const _mixerInnerWidthFour = 388.0;

/// Matches [RotaryKnob] md column: label (8) + gap (2) + dial (36).
const _gainHeaderHeight = 8.0 + 2.0 + 36.0;

/// Center mixer: Tauri `DeckMixer` layout wired to [EngineTransport].
class MixerStrip extends ConsumerWidget {
  const new({super.key});

  /// Vertical breathing room at the top of the mixer cell. The crossfader foot
  /// runs all the way to the cell's bottom edge.
  static const verticalInset = 8.0;

  /// Deck gutter the strip owns on each side. It keeps the mixer's inner
  /// columns in place while the crossfader endpoint cells fill the space up to
  /// the deck card borders.
  static const gutter = MixerPaneMetrics.mixerBleed;

  /// The strip's own width, without the deck gutters.
  static double widthFor({required bool fourDecks, required bool meters}) =>
      fourDecks
      ? _mixerInnerWidthFour
      : meters
      ? _mixerInnerWidthWithMeters
      : _mixerInnerWidthNoMeters;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = context.theme;
    final layout = ref.watch(
      appSettingsProvider.select((async) {
        final settings = async.value;
        return (
          showMeters: showsDeckMeters(settings),
          showCrossfader: settings?.showCrossfader ?? true,
          numDecks: settings?.numDecks ?? 2,
          mono: deckMetersMono(settings),
        );
      }),
    );
    final showMeters = layout.showMeters;
    final showCrossfader = layout.showCrossfader;
    final numDecks = layout.numDecks;
    final innerWidth = MixerStrip.widthFor(
      fourDecks: numDecks == 4,
      meters: showMeters,
    );
    return Padding(
      padding: EdgeInsets.only(
        top: MixerStrip.verticalInset,
        // With no foot the column keeps the old bottom breathing room; the
        // crossfader panel itself runs to the cell's bottom edge.
        bottom: showCrossfader ? 0 : MixerStrip.verticalInset,
      ),
      child: SizedBox(
        width: innerWidth + 2 * gutter,
        child: Column(
          spacing: 8,
          children: [
            Text(
              'Mixer',
              style: theme.typography.body.xs2.copyWith(
                fontWeight: .w600,
                letterSpacing: 1.6,
                color: theme.colors.mutedForeground,
              ),
            ),
            Expanded(
              child: _MixerChannels(
                numDecks: numDecks,
                showMeters: showMeters,
                mono: layout.mono,
              ),
            ),
            // Settings → Layout → Crossfader: the foot goes with the rule.
            if (showCrossfader) const CrossfaderPanel(edgeFill: gutter),
          ],
        ),
      ),
    );
  }
}

class _MixerChannels extends ConsumerWidget {
  const new({
    required this.numDecks,
    required this.showMeters,
    required this.mono,
  });

  /// Deck count, meter switch and meter mode, all from [MixerStrip]'s build:
  /// the strip sets its own width from the same values, so the columns can
  /// never be laid out for a deck count the width was not sized for.
  final int numDecks;
  final bool showMeters;
  final bool mono;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final enabled = ref.watch(engineRunningProvider);
    if (numDecks == 2) {
      return Row(
        mainAxisAlignment: .center,
        crossAxisAlignment: .stretch,
        spacing: 8,
        children: [
          _EqColumn(deckId: 0, accent: .a, enabled: enabled),
          _VolumeColumn(deckId: 0, accent: .a, enabled: enabled),
          if (showMeters) _LevelMetersColumn(mono: mono, deckIds: const [0, 1]),
          _VolumeColumn(deckId: 1, accent: .b, enabled: enabled),
          _EqColumn(deckId: 1, accent: .b, enabled: enabled),
        ],
      );
    }
    return Row(
      mainAxisAlignment: .center,
      crossAxisAlignment: .stretch,
      spacing: showMeters && !mono ? 4 : 8,
      children: [
        for (final deckId in const [0, 1])
          _EqColumn(
            deckId: deckId,
            accent: deckAccentFor(deckId)!,
            enabled: enabled,
          ),
        for (final deckId in const [0, 1])
          _VolumeColumn(
            deckId: deckId,
            accent: deckAccentFor(deckId)!,
            enabled: enabled,
          ),
        if (showMeters)
          _LevelMetersColumn(mono: mono, deckIds: const [0, 1, 2, 3]),
        for (final deckId in const [2, 3])
          _VolumeColumn(
            deckId: deckId,
            accent: deckAccentFor(deckId)!,
            enabled: enabled,
          ),
        for (final deckId in const [2, 3])
          _EqColumn(
            deckId: deckId,
            accent: deckAccentFor(deckId)!,
            enabled: enabled,
          ),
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
    final accentColor = deckInk(accent, context.theme.colors.brightness);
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
      enabled: enabled,
    );
    return FittedBox(
      fit: .scaleDown,
      alignment: .topCenter,
      child: Column(
        mainAxisSize: .min,
        children: [
          knob(_EqField.high),
          const SizedBox(height: 4),
          knob(_EqField.mid),
          const SizedBox(height: 4),
          knob(_EqField.low),
          const SizedBox(height: 4),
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
    required this.enabled,
  });

  final int deckId;
  final _EqField field;
  final bool stemsMode;
  final Color accentColor;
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
          child: _VolumeFader(deckId: deckId, accent: accent, enabled: enabled),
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
    final accentColor = deckInk(accent, context.theme.colors.brightness);
    final gainTrim = ref.watch(
      deckMixerChannelProvider(deckId).select((c) => c.gainTrim),
    );
    return RotaryKnob(
      label: 'GAIN',
      value: gainTrim,
      center: kControlNormCenter,
      accentColor: accentColor,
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
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Center(
        child: SizedBox(
          width: _faderMinHitWidth,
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
        ),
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
  const new({
    required this.cue,
    required this.onCue,
    this.disabled = false,
    this.spacer = false,
  });

  final bool cue;
  final VoidCallback onCue;
  final bool disabled;
  final bool spacer;

  @override
  Widget build(BuildContext context) {
    if (spacer) {
      return const SizedBox(height: _columnFooterHeight);
    }
    final theme = context.theme;
    return SizedBox(
      height: _columnFooterHeight,
      child: Center(
        child: AppTooltip(
          tip: 'Headphone cue',
          child: MixerButton.icon(
            variant: cue ? .secondary : .ghost,
            size: .sm,
            selected: cue,
            semanticsLabel: 'Headphone cue',
            // Keep the regular `sm` content insets so the footer hit area does
            // not shrink now that the icon construction is used.
            padding: mixarAppSmContentPadding,
            onPress: disabled ? null : onCue,
            child: Icon(
              LucideIcons.headphones,
              size: 14,
              color: cue ? theme.colors.primary : theme.colors.mutedForeground,
            ),
          ),
        ),
      ),
    );
  }
}

/// VU ladders between faders. Mono/stereo comes from saved settings.
class _LevelMetersColumn extends ConsumerWidget {
  const new({required this.mono, required this.deckIds});

  final bool mono;
  final List<int> deckIds;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = mono ? LevelMeterMode.mono : LevelMeterMode.stereo;
    return Column(
      children: [
        const ExcludeSemantics(child: SizedBox(height: _gainHeaderHeight)),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
            child: Row(
              mainAxisAlignment: .center,
              crossAxisAlignment: .stretch,
              children: [
                for (var i = 0; i < deckIds.length; i++) ...[
                  if (i > 0) const SizedBox(width: 2),
                  RepaintBoundary(
                    child: _LiveLevelMeter(deckId: deckIds[i], mode: mode),
                  ),
                ],
              ],
            ),
          ),
        ),
        _MixerCueFooter(cue: false, onCue: () {}, spacer: true),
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
