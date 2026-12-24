import 'package:flutter/widgets.dart';
import 'package:gui_flutter/widgets/shell/m_tappable.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';

/// One pill choice in a top-bar panel: outline + secondary fill at rest,
/// primaryTint without an outline when selected. Disabled when [onPress] is
/// null.
///
/// [joined] is for a segment inside a shared outer pill (the Effect choice):
/// the outer pill draws the outline and fill, so only the selected segment
/// paints primaryTint and the unselected half stays transparent and muted.
class PanelChoiceButton extends StatelessWidget {
  const new({
    required this.child,
    required this.selected,
    required this.onPress,
    this.semanticsLabel,
    this.height = 48,
    this.width,
    this.padding = EdgeInsets.zero,
    this.joined = false,
    super.key,
  });

  final Widget child;
  final bool selected;
  final VoidCallback? onPress;
  final String? semanticsLabel;
  final double height;
  final double? width;
  final EdgeInsetsGeometry padding;
  final bool joined;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final enabled = onPress != null;
    final idleFill = selected
        ? theme.colors.primaryTint
        : (joined ? const Color(0x00000000) : theme.colors.secondary);
    final unselectedColor = joined
        ? theme.colors.mutedForeground
        : theme.colors.secondaryForeground;
    final textColor = selected
        ? (enabled
              ? theme.colors.primary
              : theme.colors.disable(theme.colors.primary))
        : (enabled ? unselectedColor : theme.colors.disable(unselectedColor));
    return MTappable(
      onPress: onPress,
      selected: selected,
      semanticsLabel: semanticsLabel,
      builder: (context, state) {
        final fill = state.active && !selected
            ? (joined
                  ? theme.hoverWash
                  : theme.colors.hover(theme.colors.secondary))
            : idleFill;
        final radius = theme.style.borderRadius.pill;
        Widget box = Opacity(
          opacity: enabled ? 1 : theme.colors.disabledOpacity,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: fill,
              border: selected || joined
                  ? null
                  : Border.all(
                      color: theme.colors.border,
                      width: theme.style.borderWidth,
                    ),
              borderRadius: radius,
            ),
            child: SizedBox(
              width: width,
              height: height,
              child: Center(
                child: Padding(
                  padding: padding,
                  child: DefaultTextStyle(
                    style: theme.typography.body.sm.copyWith(
                      color: textColor,
                      fontWeight: FontWeight.w600,
                      height: 1,
                    ),
                    child: IconTheme.merge(
                      data: IconThemeData(color: textColor, size: 16),
                      child: child,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        if (state.focused && enabled) {
          box = DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: radius,
              border: Border.all(color: theme.colors.primary, width: 2),
            ),
            child: box,
          );
        }
        return box;
      },
    );
  }
}
