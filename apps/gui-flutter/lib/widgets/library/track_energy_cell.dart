import 'package:flutter/widgets.dart';
import 'package:gui_flutter/core/utils/library_list_layout.dart';
import 'package:gui_flutter/widgets/shell/app_tooltip.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// Trailing energy cell for one-line compact rows: flame icon and value.
class TrackEnergyCell extends StatelessWidget {
  const new({required this.energy, super.key});

  final int? energy;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final level = energy;
    return SizedBox(
      width: kTrackEnergyColumnWidth,
      child: Semantics(
        label: level == null
            ? 'Energy not available'
            : 'Energy $level out of 10',
        excludeSemantics: true,
        child: AppTooltip(
          tip: 'Energy',
          excludeFromSemantics: true,
          child: Center(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  LucideIcons.flame,
                  size: 14,
                  color: theme.colors.mutedForeground,
                ),
                const SizedBox(width: 4),
                Text(
                  level?.toString() ?? '—',
                  maxLines: 1,
                  style: theme.typography.body.sm.copyWith(
                    color: level == null ? theme.colors.mutedForeground : null,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
