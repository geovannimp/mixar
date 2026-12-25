import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gui_flutter/core/models/bus_enums.dart';
import 'package:gui_flutter/core/models/engine_ui.dart';
import 'package:gui_flutter/core/theme/deck_accent.dart';
import 'package:gui_flutter/providers/mixer/engine_providers.dart';
import 'package:gui_flutter/providers/settings/settings_providers.dart';
import 'package:gui_flutter/widgets/mixer/fader_slider.dart';
import 'package:gui_flutter/widgets/mixer/layout/mixer_slot.dart';
import 'package:gui_flutter/widgets/mixer/mixer_button.dart';
import 'package:gui_flutter/widgets/mixer/mixer_command.dart';
import 'package:gui_flutter/widgets/shell/mixar_menu_anchor.dart';
import 'package:gui_flutter/widgets/shell/mixar_menu_group.dart';
import 'package:gui_flutter/widgets/shell/mixar_menu_item.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// Mixer foot: the crossfader on the shared secondary surface.
///
/// Shared with the waveform centre column: that placement has no mixer above
/// it, so it keeps the 1px top rule ([showTopRule]); the mixer omits it so the
/// two surfaces read as one.
class CrossfaderPanel extends ConsumerWidget {
  const new({this.showTopRule = true, this.height, super.key});

  /// Draw the 1px top rule (only under a centre waveform column).
  final bool showTopRule;

  /// Height supplied by the layout plan so a 2-deck crossfader matches the
  /// active deck transport block (64px wide decks, 54px narrow decks).
  final double? height;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = context.theme;
    final fourDecks = ref.watch(
      appSettingsProvider.select((settings) {
        final value = settings.value;
        return (value?.numDecks ?? 2) == 4;
      }),
    );
    final resolvedHeight =
        height ?? MixerPaneMetrics.crossfaderHeight(fourDecks: fourDecks);
    return ColoredBox(
      color: theme.colors.secondary,
      child: SizedBox(
        height: resolvedHeight,
        child: Stack(
          fit: StackFit.expand,
          children: [
            const _CrossfaderStrip(),
            if (showTopRule)
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                child: SizedBox(
                  height: theme.style.borderWidth,
                  child: ColoredBox(
                    key: const ValueKey('crossfader-rule'),
                    color: theme.colors.border,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _CrossfaderStrip extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.symmetric(
        horizontal: MixerPaneMetrics.crossfaderEdgeInset,
      ),
      child: Row(
        spacing: MixerPaneMetrics.crossfaderGap,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: MixerPaneMetrics.crossfaderAssignButton,
            child: Center(
              child: _CrossfaderAssignmentMenu(
                key: ValueKey('crossfader-assign-a'),
                side: CrossfaderAssign.a,
              ),
            ),
          ),
          Expanded(child: _CrossfaderFader()),
          SizedBox(
            width: MixerPaneMetrics.crossfaderAssignButton,
            child: Center(
              child: _CrossfaderAssignmentMenu(
                key: ValueKey('crossfader-assign-b'),
                side: CrossfaderAssign.b,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Crossfader drags rebuild only the fader, never the assignment menus.
class _CrossfaderFader extends ConsumerWidget {
  const new();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final enabled = ref.watch(engineRunningProvider);
    final crossfaderDisabled = ref.watch(crossfaderDisabledProvider);
    final crossfader = ref.watch(crossfaderProvider) * 100;
    return Center(
      child: SizedBox(
        height: MixerPaneMetrics.crossfaderFaderHeight,
        width: double.infinity,
        child: FaderSlider(
          orientation: .horizontal,
          value: crossfader,
          defaultValue: EngineUiSnapshot.empty.crossfader * 100,
          step: 0.05,
          showIndicator: false,
          showMarkers: true,
          centerNotch: true,
          disabled: !enabled || crossfaderDisabled,
          onValueChange: (next) {
            unawaited(
              runMixerCommand(context, () => setCrossfader(ref, next / 100)),
            );
          },
        ),
      ),
    );
  }
}

class _CrossfaderAssignmentMenu extends ConsumerWidget {
  const new({required this.side, super.key});

  final CrossfaderAssign side;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final enabled =
        ref.watch(engineRunningProvider) &&
        !ref.watch(crossfaderDisabledProvider);
    final theme = context.theme;
    final label = side == CrossfaderAssign.a ? 'A' : 'B';
    final commandContext = context;
    final color = deckInk(
      side == CrossfaderAssign.a ? DeckAccent.a : DeckAccent.b,
      theme.colors.brightness,
    );
    return MixarMenuAnchor(
      enabled: enabled,
      minWidth: 160,
      dialogTitle: 'Crossfader $label decks',
      childBuilder: (context, controller) => MixerButton.icon(
        variant: .ghost,
        size: .lg,
        onPress: enabled ? controller.toggle : null,
        semanticsLabel: 'Crossfader $label deck assignments',
        child: Row(
          mainAxisSize: .min,
          spacing: 4,
          children: [
            Text(
              label,
              style: theme.typography.body.sm.copyWith(
                fontSize: MixerPaneMetrics.crossfaderAssignTextSize,
                color: enabled ? color : theme.colors.mutedForeground,
                fontWeight: .w600,
              ),
            ),
            Icon(
              LucideIcons.chevronDown,
              size: MixerPaneMetrics.crossfaderAssignIconSize,
              color: enabled ? color : theme.colors.mutedForeground,
            ),
          ],
        ),
      ),
      menuBuilder: (_, _) => Consumer(
        builder: (context, menuRef, _) {
          final menuEnabled =
              menuRef.watch(engineRunningProvider) &&
              !menuRef.watch(crossfaderDisabledProvider);
          final numDecks = menuRef.watch(
            appSettingsProvider.select(
              (settings) => settings.value?.numDecks ?? 2,
            ),
          );
          return MixarMenuGroup(
            children: [
              for (var deckId = 0; deckId < numDecks; deckId++)
                Consumer(
                  builder: (context, deckRef, _) {
                    final selected =
                        deckRef
                            .watch(deckMixerChannelProvider(deckId))
                            .crossfaderAssign ==
                        side;
                    final deckLabel = deckDisplayLabel(deckId);
                    final accent = deckAccentFor(deckId);
                    final deckInkColor = accent == null
                        ? context.theme.colors.foreground
                        : deckInk(accent, context.theme.colors.brightness);
                    return Semantics(
                      label: deckLabel,
                      checked: selected,
                      selected: selected,
                      child: MixarMenuItem(
                        enabled: menuEnabled,
                        title: ExcludeSemantics(
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  deckLabel,
                                  style: TextStyle(color: deckInkColor),
                                ),
                              ),
                              if (selected)
                                Icon(
                                  LucideIcons.check,
                                  size: 14,
                                  color: context.theme.colors.foreground,
                                ),
                            ],
                          ),
                        ),
                        onPress: () {
                          unawaited(
                            runMixerCommand(
                              commandContext,
                              () => setDeckCrossfaderAssign(
                                deckRef,
                                deckId,
                                selected ? CrossfaderAssign.thru : side,
                              ),
                            ),
                          );
                        },
                      ),
                    );
                  },
                ),
            ],
          );
        },
      ),
    );
  }
}
