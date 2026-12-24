import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gui_flutter/core/models/bus_enums.dart';
import 'package:gui_flutter/core/theme/deck_accent.dart';
import 'package:gui_flutter/core/utils/fx_params.dart';
import 'package:gui_flutter/providers/mixer/engine_providers.dart';
import 'package:gui_flutter/providers/settings/settings_providers.dart';
import 'package:gui_flutter/widgets/mixer/mixer_command.dart';
import 'package:gui_flutter/widgets/shell/app_tooltip.dart';
import 'package:gui_flutter/widgets/shell/header_panel_surface.dart';
import 'package:gui_flutter/widgets/shell/m_tappable.dart';
import 'package:gui_flutter/widgets/shell/mixar_slider.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:gui_flutter/widgets/shell/panel_choice_button.dart';

/// The Beat FX panel: deck routing, effect picker, beat lengths and level.
class BeatFxPanel extends ConsumerWidget {
  const new({required this.focusNode, super.key});

  final FocusNode focusNode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = context.theme;
    final labelStyle = theme.typography.body.sm.copyWith(
      color: theme.colors.mutedForeground,
      fontWeight: FontWeight.w600,
      height: 1,
    );
    final state = ref.watch(
      fxSlotsProvider.select((slots) {
        final slot = slots.length > kBeatFxSlot ? slots[kBeatFxSlot] : null;
        return (
          kind: slot?.kind ?? FxKind.echo,
          enabled: slot?.enabled ?? false,
          divisionIndex: fxDivisionIndexFrom(slot?.params),
        );
      }),
    );
    final running = ref.watch(engineRunningProvider);
    final numDecks = ref.watch(
      appSettingsProvider.select(
        (settings) =>
            settings.maybeWhen(data: (s) => s.numDecks, orElse: () => 2),
      ),
    );
    final kind = state.kind;
    final on = state.enabled;
    final divisions = fxDivisionLabels(kind);
    final selected = running && kind != FxKind.off;
    final deckGap = numDecks == 4 ? 2.0 : 4.0;
    final deckWidth = numDecks == 4 ? 40.0 : 48.0;

    return HeaderPanelSurface(
      maxHeight: MediaQuery.sizeOf(context).height,
      child: Focus(
        focusNode: focusNode,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              // Header: title, one route button per deck, then On/Off.
              SizedBox(
                height: 48,
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Beat FX',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.typography.display.md.copyWith(
                          fontWeight: FontWeight.w700,
                          height: 1,
                        ),
                      ),
                    ),
                    for (var deckId = 0; deckId < numDecks; deckId++) ...[
                      if (deckId > 0) SizedBox(width: deckGap),
                      _DeckFxRouteButton(
                        deckId: deckId,
                        width: deckWidth,
                        enabled: running,
                      ),
                    ],
                    const SizedBox(width: 12),
                    PanelChoiceButton(
                      width: 72,
                      height: 44,
                      selected: on,
                      semanticsLabel: 'Beat FX ${on ? 'on' : 'off'}',
                      onPress: selected
                          ? () => unawaited(
                              runMixerCommand(
                                context,
                                () =>
                                    setFxUnitSlotEnabled(ref, kBeatFxSlot, !on),
                              ),
                            )
                          : null,
                      child: Text(on ? 'On' : 'Off'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              // Full-width joined Effect choice.
              Container(
                height: 48,
                decoration: BoxDecoration(
                  color: theme.colors.secondary,
                  border: Border.all(
                    color: theme.colors.border,
                    width: theme.style.borderWidth,
                  ),
                  borderRadius: theme.style.borderRadius.pill,
                ),
                padding: const EdgeInsets.all(2),
                child: Row(
                  children: [
                    for (final option in const [FxKind.echo, FxKind.reverb])
                      Expanded(
                        child: PanelChoiceButton(
                          height: 44,
                          joined: true,
                          selected: option == kind,
                          semanticsLabel: 'Effect ${fxKindLabel(option)}',
                          onPress: running
                              ? () => unawaited(
                                  runMixerCommand(
                                    context,
                                    () =>
                                        setFxUnitSlot(ref, kBeatFxSlot, option),
                                  ),
                                )
                              : null,
                          child: Text(fxKindLabel(option)),
                        ),
                      ),
                  ],
                ),
              ),
              if (divisions.isNotEmpty) ...[
                const SizedBox(height: 10),
                _BeatLengthGrid(
                  divisions: divisions,
                  selectedIndex: state.divisionIndex,
                  enabled: selected,
                  onSelected: (index) {
                    unawaited(
                      runMixerCommand(
                        context,
                        () => setFxUnitDivision(ref, kBeatFxSlot, index),
                      ),
                    );
                  },
                ),
              ],
              const SizedBox(height: 16),
              // Level row: label, slider, percentage. Watches only the wet
              // level so dragging does not rebuild the rest of the panel.
              _FxLevelRow(enabled: selected, labelStyle: labelStyle),
            ],
          ),
        ),
      ),
    );
  }
}

class _FxLevelRow extends ConsumerWidget {
  const new({required this.enabled, required this.labelStyle});

  final bool enabled;
  final TextStyle labelStyle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = context.theme;
    final wet = ref.watch(
      fxSlotsProvider.select((slots) {
        final slot = slots.length > kBeatFxSlot ? slots[kBeatFxSlot] : null;
        return slot?.wet ?? 0.5;
      }),
    );
    final percent = '${(wet * 100).round()}%';
    return SizedBox(
      height: 48,
      child: Row(
        children: [
          SizedBox(
            width: 48,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                'Level',
                maxLines: 1,
                softWrap: false,
                style: labelStyle,
              ),
            ),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: AppTooltip(
              tip: 'Level / depth ${(wet * 100).round()}%',
              description: 'Wet/dry mix of the shared FX unit.',
              child: MixarSlider(
                value: wet,
                defaultValue: 0.5,
                enabled: enabled,
                trackHeight: 6,
                thumbRadius: 12,
                activeTrackColor: theme.colors.primary,
                inactiveTrackColor: theme.colors.background,
                thumbColor: theme.colors.foreground,
                thumbBorderColor: theme.colors.foreground,
                semanticLabel: 'FX level',
                semanticFormatterCallback: (value) =>
                    '${(value * 100).round()}%',
                onChanged: (value) {
                  unawaited(
                    runMixerCommand(
                      context,
                      () => setFxUnitWet(ref, kBeatFxSlot, value),
                    ),
                  );
                },
              ),
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 44,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: Text(
                percent,
                maxLines: 1,
                softWrap: false,
                textAlign: TextAlign.right,
                style: theme.typography.body.sm.copyWith(
                  fontWeight: FontWeight.w600,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _BeatLengthGrid extends StatelessWidget {
  const new({
    required this.divisions,
    required this.selectedIndex,
    required this.enabled,
    required this.onSelected,
  });

  final List<String> divisions;
  final int selectedIndex;
  final bool enabled;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        const gap = 6.0;
        final buttonWidth = (constraints.maxWidth - gap * 3) / 4;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (var i = 0; i < divisions.length; i++)
              PanelChoiceButton(
                width: buttonWidth,
                height: 48,
                selected: i == selectedIndex,
                semanticsLabel: 'Beat ${fxDivisionDisplayLabel(divisions[i])}',
                onPress: enabled ? () => onSelected(i) : null,
                child: Text(fxDivisionDisplayLabel(divisions[i])),
              ),
          ],
        );
      },
    );
  }
}

class _DeckFxRouteButton extends ConsumerWidget {
  const new({required this.deckId, required this.width, required this.enabled});

  final int deckId;
  final double width;
  final bool enabled;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = context.theme;
    final routed = ref.watch(deckFxRoutedProvider(deckId));
    final accent = deckAccentFor(deckId);
    final tone = accent == null ? null : deckTone(accent);
    final label = deckDisplayLabel(deckId).split(' ').last;
    final fill = routed && tone != null ? tone.s900 : const Color(0x00000000);
    final borderColor = routed && tone != null
        ? tone.s900
        : theme.colors.border;
    final ink = routed
        ? (tone != null ? tone.s400 : theme.colors.foreground)
        : theme.colors.mutedForeground;
    return AppTooltip(
      tip: routed ? 'FX on · Deck $label' : 'FX off · Deck $label',
      description: 'Route Deck $label through the FX unit.',
      child: MTappable(
        selected: routed,
        semanticsLabel: 'FX route Deck $label',
        onPress: enabled
            ? () {
                unawaited(
                  runMixerCommand(
                    context,
                    () => setDeckFxRouted(ref, deckId, !routed),
                  ),
                );
              }
            : null,
        builder: (context, state) {
          final radius = theme.style.borderRadius.pill;
          Widget box = Opacity(
            opacity: enabled ? 1 : theme.colors.disabledOpacity,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: state.active && !routed ? theme.hoverWash : fill,
                border: Border.all(
                  color: borderColor,
                  width: theme.style.borderWidth,
                ),
                borderRadius: radius,
              ),
              child: SizedBox(
                width: width,
                height: 44,
                child: Center(
                  child: Text(
                    label,
                    style: theme.typography.body.md.copyWith(
                      color: ink,
                      fontWeight: FontWeight.w600,
                      height: 1,
                    ),
                  ),
                ),
              ),
            ),
          );
          if (state.focused && enabled) {
            box = DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: radius,
                border: Border.all(color: theme.colors.primary, width: 2),
              ),
              child: box,
            );
          }
          return box;
        },
      ),
    );
  }
}
