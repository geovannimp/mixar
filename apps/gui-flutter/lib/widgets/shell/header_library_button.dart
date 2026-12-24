import 'package:flutter/widgets.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:gui_flutter/widgets/shell/top_bar_pill.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// Top-bar library drawer toggle. When space is tight only its label goes
/// away; the icon and semantic label stay.
class HeaderLibraryButton extends StatelessWidget {
  const new({
    required this.barHeight,
    required this.selected,
    required this.showLabel,
    required this.onPress,
    super.key,
  });

  final double barHeight;
  final bool selected;
  final bool showLabel;
  final VoidCallback onPress;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return TopBarPill(
      pressHeight: barHeight,
      visualHeight: headerButtonHeightFor(barHeight),
      selected: selected,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      semanticsLabel: 'Library',
      tooltip: 'Library',
      tooltipDescription: 'Show or hide the library drawer.',
      onPress: onPress,
      idleForeground: theme.colors.foreground,
      selectedForeground: theme.colors.primary,
      builder: (context, foreground) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(LucideIcons.library, size: 16, color: foreground),
          if (showLabel) ...[const SizedBox(width: 8), const Text('Library')],
        ],
      ),
    );
  }
}
