import 'package:flutter/widgets.dart';
import 'package:gui_flutter/core/utils/color_labels.dart';
import 'package:gui_flutter/src/rust/api/library.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';

/// Canonical colour-label dot.
class TrackColorDot extends StatelessWidget {
  const new({required this.colorLabel, this.size = 10, super.key});

  final LibraryColorLabel colorLabel;
  final double size;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final color = colorLabelColor(colorLabel);
    if (color == null) {
      return const SizedBox.shrink();
    }
    return Semantics(
      label: 'Colour ${colorLabelDisplayName(colorLabel)}',
      excludeSemantics: true,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: color,
          border: Border.all(
            color: theme.colors.border,
            width: theme.style.borderWidth,
          ),
        ),
      ),
    );
  }
}
