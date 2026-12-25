import 'package:flutter/widgets.dart';
import 'package:gui_flutter/widgets/mixer/layout/mixer_slot.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// Inline key + lock state for a narrow deck header, shown before the artist.
class DeckKeyLockLabel extends StatelessWidget {
  const new({
    required this.keyLabel,
    required this.keyLock,
    this.keyColor,
    this.enabled = true,
    super.key,
  });

  final String keyLabel;
  final Color? keyColor;
  final bool keyLock;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final on = keyLock && enabled;
    final muted = theme.colors.mutedForeground;
    final textColor = keyColor ?? (on ? theme.colors.primary : muted);
    final stateLabel = on ? 'Key lock on' : 'Key lock off';
    return Semantics(
      container: true,
      excludeSemantics: true,
      label: '$keyLabel, $stateLabel',
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: MixerPaneMetrics.deckNarrowSubtitleGap,
        children: [
          if (keyLock)
            Icon(
              LucideIcons.lock,
              size: 12,
              color: on ? theme.colors.primary : muted,
            ),
          Text(
            keyLabel,
            maxLines: 1,
            style: theme.typography.body.xs.copyWith(
              fontSize: 13,
              color: textColor,
              fontWeight: .w600,
              height: 1.1,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}
