import 'package:flutter/widgets.dart';
import 'package:gui_flutter/src/rust/api/event_mirrors.dart' show SavedLoop;
import 'package:gui_flutter/widgets/mixer/deck_tool_panel.dart';
import 'package:gui_flutter/widgets/mixer/layout/deck_layout.dart';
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
/// Wide decks lay the six lengths in one row over Set in / Set out / Loop;
/// narrow decks use three buttons per row for three rows with In / Out / Loop.
/// Pressing a length selects it and resizes an active loop without starting
/// one; the Loop button starts and stops the loop.
class DeckLoopPanel extends StatelessWidget {
  const new({
    required this.loopActive,
    required this.loopBeats,
    required this.onToggleLoop,
    required this.onSelectBeats,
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
  final ValueChanged<int> onSelectBeats;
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
    final layout =
        DeckLayoutScope.maybeOf(context) ??
        const DeckLayout(wide: true, tall: true);
    final rowHeight = layout.loopRowHeight;
    final gap = layout.loopGap;
    final inset = layout.padInset;
    final disabled = _controlsDisabled;
    final selectedIndex = autoLoopBeatIndex(loopBeats);

    Widget lengthButton(int index) {
      final beats = kAutoLoopBeats[index];
      final label = '$beats ${beats == 1 ? 'beat' : 'beats'}';
      return Expanded(
        child: deckToolButton(
          height: rowHeight,
          semanticsLabel: label,
          tip: label,
          selected: index == selectedIndex,
          onPress: disabled ? null : () => onSelectBeats(beats),
          padding: EdgeInsets.zero,
          child: Text('$beats'),
        ),
      );
    }

    Widget lengthRow(Iterable<int> indexes) {
      final values = indexes.toList();
      return Row(
        children: [
          for (var i = 0; i < values.length; i++) ...[
            if (i > 0) SizedBox(width: gap),
            lengthButton(values[i]),
          ],
        ],
      );
    }

    Widget actionButton({
      required String wideLabel,
      required String narrowLabel,
      required String semanticsLabel,
      required VoidCallback onPress,
      bool selected = false,
      bool pending = false,
      IconData? icon,
    }) {
      final label = layout.wide ? wideLabel : narrowLabel;
      return Expanded(
        child: deckToolButton(
          height: rowHeight,
          semanticsLabel: semanticsLabel,
          tone: DeckToolButtonTone.outlined,
          selected: selected,
          pending: pending,
          onPress: disabled ? null : onPress,
          padding: EdgeInsets.zero,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: layout.loopIconSize),
                const SizedBox(width: 4),
              ],
              Text(label),
            ],
          ),
        ),
      );
    }

    List<Widget> rows;
    if (layout.wide) {
      rows = [
        lengthRow(List.generate(kAutoLoopBeats.length, (i) => i)),
        SizedBox(height: gap),
        Row(
          children: [
            actionButton(
              wideLabel: 'Set in',
              narrowLabel: 'In',
              semanticsLabel: 'Set loop in',
              pending: loopPending,
              onPress: onLoopIn,
            ),
            SizedBox(width: gap),
            actionButton(
              wideLabel: 'Set out',
              narrowLabel: 'Out',
              semanticsLabel: 'Set loop out',
              onPress: onLoopOut,
            ),
            SizedBox(width: gap),
            actionButton(
              wideLabel: 'Loop',
              narrowLabel: 'Loop',
              semanticsLabel: 'Toggle loop',
              selected: loopActive,
              icon: LucideIcons.repeat2,
              onPress: onToggleLoop,
            ),
          ],
        ),
      ];
    } else {
      rows = [
        lengthRow(const [0, 1, 2]),
        SizedBox(height: gap),
        lengthRow(const [3, 4, 5]),
        SizedBox(height: gap),
        Row(
          children: [
            actionButton(
              wideLabel: 'Set in',
              narrowLabel: 'In',
              semanticsLabel: 'Set loop in',
              pending: loopPending,
              onPress: onLoopIn,
            ),
            SizedBox(width: gap),
            actionButton(
              wideLabel: 'Set out',
              narrowLabel: 'Out',
              semanticsLabel: 'Set loop out',
              onPress: onLoopOut,
            ),
            SizedBox(width: gap),
            actionButton(
              wideLabel: 'Loop',
              narrowLabel: 'Loop',
              semanticsLabel: 'Toggle loop',
              selected: loopActive,
              icon: LucideIcons.repeat2,
              onPress: onToggleLoop,
            ),
          ],
        ),
      ];
    }

    final body = Padding(
      padding: EdgeInsets.symmetric(horizontal: inset),
      child: DeckToolScrollArea(
        center: true,
        scrollKey: const ValueKey('deck-loop-scroll'),
        child: SizedBox(
          width: double.infinity,
          child: Column(mainAxisSize: MainAxisSize.min, children: rows),
        ),
      ),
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
