import 'package:flutter/widgets.dart';
import 'package:gui_flutter/core/theme/mixar_button_style.dart';
import 'package:gui_flutter/core/theme/mixar_style.dart';
import 'package:gui_flutter/src/rust/api/event_mirrors.dart' show SavedLoop;
import 'package:gui_flutter/widgets/mixer/deck_tool_panel.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// Tauri `AUTO_LOOP_BEATS`.
const kAutoLoopBeats = [1, 2, 4, 8, 16, 32];

/// Index of [beats] in [kAutoLoopBeats], else the index of `4`.
int autoLoopBeatIndex(int beats) {
  final i = kAutoLoopBeats.indexOf(beats);
  return i >= 0 ? i : kAutoLoopBeats.indexOf(4);
}

/// Step [beats] by [delta] slots within [kAutoLoopBeats], clamped.
int stepAutoLoopBeats(int beats, int delta) {
  final next = (autoLoopBeatIndex(beats) + delta).clamp(
    0,
    kAutoLoopBeats.length - 1,
  );
  return kAutoLoopBeats[next];
}

/// Slot used for save/recall of the loop length chip (Tauri: beat index, max 7).
int autoLoopSlotForBeats(int beats) => autoLoopBeatIndex(beats).clamp(0, 7);

/// Saved loop under [positionMs]: playhead inside `[in, out]`, tightest span,
/// then lowest slot.
SavedLoop? savedLoopAtPosition(List<SavedLoop> loops, int positionMs) {
  SavedLoop? best;
  var bestSpan = 1 << 30;
  for (final loop in loops) {
    if (positionMs < loop.inMs || positionMs > loop.outMs) {
      continue;
    }
    final span = loop.outMs - loop.inMs;
    if (best == null ||
        span < bestSpan ||
        (span == bestSpan && loop.slot < best.slot)) {
      best = loop;
      bestSpan = span;
    }
  }
  return best;
}

/// Nearest listed auto-loop beat length for a region, given track [bpm].
int beatsFromLoopMs({
  required int inMs,
  required int outMs,
  required double? bpm,
}) {
  if (bpm == null || !bpm.isFinite || bpm <= 0) {
    return 4;
  }
  final ms = (outMs - inMs).clamp(1, 1 << 30);
  final beats = ms * bpm / 60000.0;
  var best = kAutoLoopBeats.first;
  var bestDist = (beats - best).abs();
  for (final candidate in kAutoLoopBeats.skip(1)) {
    final dist = (beats - candidate).abs();
    if (dist < bestDist) {
      best = candidate;
      bestDist = dist;
    }
  }
  return best;
}

/// Deck loop controls on the shared deck-tool scaffold.
///
/// ```text
/// Length
/// −   4 beats   +
/// Region
/// [ Set in ]  [ Set out ]
/// [        Loop        ]
/// ```
class DeckLoopPanel extends StatelessWidget {
  const new({
    required this.loopActive,
    required this.loopBeats,
    required this.onToggleLoop,
    required this.onHalveBeats,
    required this.onDoubleBeats,
    required this.onLoopIn,
    required this.onLoopOut,
    this.loopPending = false,
    this.hasTrack = false,
    this.disabled = false,
    this.bordered = true,
    this.railOnRight = false,
    super.key,
  });

  final bool loopActive;
  final bool loopPending;
  final int loopBeats;
  final VoidCallback onToggleLoop;
  final VoidCallback onHalveBeats;
  final VoidCallback onDoubleBeats;
  final VoidCallback onLoopIn;
  final VoidCallback onLoopOut;

  /// When false, controls are disabled (Tauri `!deck.track`).
  final bool hasTrack;

  final bool disabled;

  /// When false, skips the outer bordered chrome (parent supplies it).
  final bool bordered;

  /// Whether the performance tab rail sits on the right edge of the panel.
  final bool railOnRight;

  bool get _controlsDisabled => disabled || !hasTrack;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final active = loopActive;
    final disabled = _controlsDisabled;
    final beatIndex = autoLoopBeatIndex(loopBeats);

    Widget iconAction({
      required String tip,
      required IconData icon,
      required VoidCallback? onPress,
      bool forceDisabled = false,
    }) {
      return deckToolIconAction(
        tip: tip,
        icon: icon,
        onPress: (disabled || forceDisabled) ? null : onPress,
      );
    }

    Widget valueChip() {
      final style = theme.typography.mono.sm.copyWith(
        fontWeight: FontWeight.w700,
        fontFeatures: const [FontFeature.tabularFigures()],
      );
      return ConstrainedBox(
        constraints: BoxConstraints(
          minHeight: theme.style.sizes.height(MixarSize.xl),
        ),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: theme.colors.background.withValues(alpha: 0.8),
            border: Border.all(color: theme.colors.border),
            borderRadius: theme.style.borderRadius.pill,
          ),
          child: Center(
            child: Text(
              '$loopBeats ${loopBeats == 1 ? 'beat' : 'beats'}',
              style: style,
            ),
          ),
        ),
      );
    }

    Widget lengthGroup(DeckToolLayout layout) {
      final minus = iconAction(
        tip: 'Halve loop length',
        icon: LucideIcons.minus,
        forceDisabled: beatIndex <= 0,
        onPress: onHalveBeats,
      );
      final plus = iconAction(
        tip: 'Double loop length',
        icon: LucideIcons.plus,
        forceDisabled: beatIndex >= kAutoLoopBeats.length - 1,
        onPress: onDoubleBeats,
      );
      return deckToolIconPair(
        layout: layout,
        leading: minus,
        center: valueChip(),
        trailing: plus,
      );
    }

    Widget regionGroup(DeckToolLayout layout) {
      final setIn = deckToolLabelledAction(
        label: 'Set in',
        semanticsLabel: 'Set loop in',
        variant: loopPending
            ? MixarButtonVariant.secondary
            : MixarButtonVariant.outline,
        onPress: disabled ? null : onLoopIn,
      );
      final setOut = deckToolLabelledAction(
        label: 'Set out',
        semanticsLabel: 'Set loop out',
        onPress: disabled ? null : onLoopOut,
      );
      if (layout == DeckToolLayout.ultra) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [setIn, const SizedBox(height: 8), setOut],
        );
      }
      return Row(
        children: [
          Expanded(child: setIn),
          const SizedBox(width: 8),
          Expanded(child: setOut),
        ],
      );
    }

    final loopAction = deckToolLabelledAction(
      label: 'Loop',
      semanticsLabel: 'Toggle loop',
      variant: active ? MixarButtonVariant.tonal : MixarButtonVariant.outline,
      onPress: disabled ? null : onToggleLoop,
    );

    final body = LayoutBuilder(
      builder: (context, constraints) {
        final metrics = deckToolMetricsOf(
          constraints,
          railOnRight: railOnRight,
        );
        final controls = Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            deckToolGroupLabel(context, 'Length', bottom: metrics.labelGap),
            lengthGroup(metrics.layout),
            SizedBox(height: metrics.groupGap),
            deckToolGroupLabel(context, 'Region', bottom: metrics.labelGap),
            regionGroup(metrics.layout),
            SizedBox(height: metrics.groupGap),
            loopAction,
          ],
        );
        return deckToolFrame(
          metrics: metrics,
          scrollKey: const ValueKey('deck-loop-scroll'),
          child: controls,
        );
      },
    );

    if (!bordered) {
      return body;
    }

    return DecoratedBox(
      decoration: deckToolSurfaceDecoration(context),
      child: body,
    );
  }
}
