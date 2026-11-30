import 'package:flutter/widgets.dart';
import 'package:gui_flutter/core/utils/library_list_layout.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';

/// Fixed-width cell aligned with the library's Energy heading.
class TrackEnergyCell extends StatelessWidget {
  const new({required this.energy, super.key});

  final int? energy;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final level = energy;
    return SizedBox(
      width: kTrackEnergyColumnWidth,
      child: Text(
        level?.toString() ?? '—',
        semanticsLabel: level == null
            ? 'Energy not available'
            : 'Energy $level out of 10',
        textAlign: TextAlign.center,
        maxLines: 1,
        style: theme.typography.body.sm.copyWith(
          color: level == null ? theme.colors.mutedForeground : null,
        ),
      ),
    );
  }
}
