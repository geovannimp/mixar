import 'package:flutter/widgets.dart';
import 'package:gui_flutter/widgets/shell/app_tooltip.dart';
import 'package:gui_flutter/widgets/shell/m_tappable.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';

/// Small circular library control whose press area can be larger than its look.
///
/// The visual circle is [visualSize] square; the hit box is [pressSize] high
/// (48 by default), so 36/40 px controls still meet the library's touch target.
class LibraryIconButton extends StatelessWidget {
  const new({
    required this.icon,
    required this.semanticsLabel,
    required this.onPress,
    this.onSecondaryPress,
    this.tip,
    this.visualSize = 40,
    this.iconSize = 20,
    this.pressHeight = 48,
    this.pressWidth,
    this.selected = false,
    this.outlined = false,
    this.iconColor,
    this.backgroundColor,
    super.key,
  });

  final IconData icon;
  final String semanticsLabel;
  final VoidCallback? onPress;
  final VoidCallback? onSecondaryPress;
  final String? tip;
  final double visualSize;
  final double iconSize;
  final double pressHeight;
  final double? pressWidth;
  final bool selected;
  final bool outlined;
  final Color? iconColor;
  final Color? backgroundColor;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final colors = theme.colors;
    final borderWidth = theme.style.borderWidth;
    final button = MTappable(
      onPress: onPress,
      onSecondaryPress: onSecondaryPress,
      selected: selected,
      semanticsLabel: semanticsLabel,
      builder: (context, state) {
        final background =
            backgroundColor ??
            (selected
                ? colors.primaryTint
                : outlined
                ? colors.card
                : state.hovered || state.pressed
                ? theme.hoverWash
                : const Color(0x00000000));
        final foreground =
            iconColor ?? (selected ? colors.primary : colors.mutedForeground);
        final focusBorder = state.focused && !state.disabled
            ? Border.all(color: colors.primary, width: 2)
            : null;
        final box = SizedBox.square(
          dimension: visualSize,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: background,
              shape: BoxShape.circle,
              border:
                  focusBorder ??
                  (outlined
                      ? Border.all(color: colors.border, width: borderWidth)
                      : null),
            ),
            child: Center(
              child: Icon(icon, size: iconSize, color: foreground),
            ),
          ),
        );
        return SizedBox(
          width: pressWidth ?? visualSize,
          height: pressHeight,
          child: Center(child: box),
        );
      },
    );
    return AppTooltip(
      tip: tip ?? semanticsLabel,
      excludeFromSemantics: true,
      child: button,
    );
  }
}
