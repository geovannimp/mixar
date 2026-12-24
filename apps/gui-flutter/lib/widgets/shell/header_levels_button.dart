import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gui_flutter/providers/mixer/engine_providers.dart';
import 'package:gui_flutter/widgets/mixer/level_meter.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:gui_flutter/widgets/shell/top_bar_pill.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// Top-bar master levels opener. The meter watches its own provider so the
/// 30 Hz update never rebuilds the button chrome.
class HeaderLevelsButton extends StatelessWidget {
  const new({
    required this.barHeight,
    required this.selected,
    required this.showMeter,
    required this.onPress,
    this.focusNode,
    super.key,
  });

  final double barHeight;
  final bool selected;
  final bool showMeter;
  final VoidCallback onPress;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return TopBarPill(
      pressHeight: barHeight,
      visualHeight: headerButtonHeightFor(barHeight),
      selected: selected,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      semanticsLabel: 'Master levels',
      tooltip: 'Master levels',
      tooltipDescription: 'Master output and headphone levels.',
      focusNode: focusNode,
      onPress: onPress,
      idleForeground: theme.colors.foreground,
      selectedForeground: theme.colors.primary,
      builder: (context, foreground) => Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 8,
        children: [
          Icon(LucideIcons.volume2, size: 16, color: foreground),
          if (showMeter)
            const SizedBox(
              key: ValueKey('master-meter'),
              width: 47,
              height: 13,
              child: RepaintBoundary(child: _HeaderMasterMeter()),
            ),
        ],
      ),
    );
  }
}

class _HeaderMasterMeter extends ConsumerWidget {
  const new();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final levels = ref.watch(masterLevelsProvider);
    return LevelMeter(
      levels: levels,
      mode: LevelMeterMode.stereo,
      orientation: LevelMeterOrientation.horizontal,
    );
  }
}
