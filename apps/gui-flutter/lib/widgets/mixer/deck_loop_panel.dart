import 'package:flutter/widgets.dart';
import 'package:gui_flutter/core/theme/mixar_button_style.dart';
import 'package:gui_flutter/src/rust/api/event_mirrors.dart' show SavedLoop;
import 'package:gui_flutter/widgets/mixer/deck_tool_panel.dart';
import 'package:gui_flutter/widgets/mixer/mixer_button.dart';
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
        constraints: const BoxConstraints(minHeight: kDeckToolTouchTarget),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: active
                ? theme.colors.primaryTint
                : theme.colors.background.withValues(alpha: 0.8),
            border: Border.all(
              color: active ? theme.colors.primaryDim : theme.colors.border,
            ),
            borderRadius: theme.style.borderRadius.md,
          ),
          child: Center(child: Text('$loopBeats beats', style: style)),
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
      return switch (layout) {
        DeckToolLayout.wide => Row(
          children: [
            minus,
            const SizedBox(width: 8),
            Expanded(child: valueChip()),
            const SizedBox(width: 8),
            plus,
          ],
        ),
        DeckToolLayout.stacked => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            valueChip(),
            const SizedBox(height: 8),
            Row(children: [minus, const Spacer(), plus]),
          ],
        ),
        DeckToolLayout.ultra => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            valueChip(),
            const SizedBox(height: 8),
            Center(child: minus),
            const SizedBox(height: 8),
            Center(child: plus),
          ],
        ),
      };
    }

    Widget labelledAction({
      required String label,
      required String semanticsLabel,
      required VoidCallback onPress,
      required bool lit,
    }) {
      return LayoutBuilder(
        builder: (context, constraints) {
          // MixerButton lays its label out in a Row, which gives children an
          // unbounded width. A fixed text width lets the label wrap instead of
          // overflowing the ultra-narrow four-deck pane.
          final padding = EdgeInsets.symmetric(
            horizontal: constraints.maxWidth < 140 ? 2 : 10,
            vertical: 12,
          );
          final textWidth = constraints.hasBoundedWidth
              ? (constraints.maxWidth - padding.horizontal).clamp(
                  0.0,
                  double.infinity,
                )
              : null;
          return ConstrainedBox(
            constraints: const BoxConstraints(minHeight: kDeckToolTouchTarget),
            child: MixerButton(
              variant: lit
                  ? MixarButtonVariant.secondary
                  : MixarButtonVariant.outline,
              size: .sm,
              padding: padding,
              semanticsLabel: semanticsLabel,
              onPress: disabled ? null : onPress,
              child: SizedBox(
                width: textWidth,
                child: Text(
                  label,
                  textAlign: TextAlign.center,
                  style: deckToolActionStyle(context),
                ),
              ),
            ),
          );
        },
      );
    }

    Widget regionGroup(DeckToolLayout layout) {
      final setIn = labelledAction(
        label: 'Set in',
        semanticsLabel: 'Set loop in',
        lit: loopPending,
        onPress: onLoopIn,
      );
      final setOut = labelledAction(
        label: 'Set out',
        semanticsLabel: 'Set loop out',
        lit: false,
        onPress: onLoopOut,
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

    final loopAction = labelledAction(
      label: 'Loop',
      semanticsLabel: 'Toggle loop',
      lit: active,
      onPress: onToggleLoop,
    );

    final body = LayoutBuilder(
      builder: (context, constraints) {
        final groupWidth = constraints.maxWidth - 32;
        final layout = deckToolLayoutFor(groupWidth);
        final wide = layout == DeckToolLayout.wide;
        final ultra = layout == DeckToolLayout.ultra;
        final short =
            wide &&
            constraints.hasBoundedHeight &&
            constraints.maxHeight < kDeckToolShortHeight;
        final labelGap = short ? 0.0 : (wide ? 6.0 : 2.0);
        final groupGap = short ? 2.0 : (wide ? 12.0 : 8.0);
        final controls = ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 280),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              deckToolGroupLabel(context, 'Length', bottom: labelGap),
              lengthGroup(layout),
              SizedBox(height: groupGap),
              deckToolGroupLabel(context, 'Region', bottom: labelGap),
              regionGroup(layout),
              SizedBox(height: groupGap),
              loopAction,
            ],
          ),
        );
        return Padding(
          padding: EdgeInsets.symmetric(
            // A single 48 dp target must fit the four-deck pane's 49 px
            // control area once the 48 px tab rail is taken out.
            horizontal: ultra ? 4 : 16,
            vertical: wide ? (short ? 4 : 16) : 8,
          ),
          child: DeckToolScrollArea(
            center: wide,
            scrollKey: const ValueKey('deck-loop-scroll'),
            child: controls,
          ),
        );
      },
    );

    if (!bordered) {
      return ColoredBox(
        color: active ? theme.colors.primaryTint : const Color(0x00000000),
        child: body,
      );
    }

    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border.all(
          color: active ? theme.colors.primaryDim : theme.colors.border,
        ),
        borderRadius: theme.style.borderRadius.md,
        color: active
            ? theme.colors.primaryTint
            : theme.colors.background.withValues(alpha: 0.8),
      ),
      child: body,
    );
  }
}
