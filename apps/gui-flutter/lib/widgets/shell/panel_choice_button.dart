import 'package:flutter/widgets.dart';
import 'package:gui_flutter/widgets/shell/m_tappable.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';

/// One pill choice in a top-bar panel: outline + secondary fill at rest,
/// primaryTint without an outline when selected. Disabled when [onPress] is
/// null.
class PanelChoiceButton extends StatelessWidget {
  const new({
    required this.child,
    required this.selected,
    required this.onPress,
    this.semanticsLabel,
    this.height = 48,
    this.width,
    this.padding = EdgeInsets.zero,
    super.key,
  });

  final Widget child;
  final bool selected;
  final VoidCallback? onPress;
  final String? semanticsLabel;
  final double height;
  final double? width;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final enabled = onPress != null;
    final idleFill = selected
        ? theme.colors.primaryTint
        : theme.colors.secondary;
    final textColor = selected
        ? (enabled
              ? theme.colors.primary
              : theme.colors.disable(theme.colors.primary))
        : (enabled
              ? theme.colors.foreground
              : theme.colors.disable(theme.colors.secondaryForeground));
    return MTappable(
      onPress: onPress,
      selected: selected,
      semanticsLabel: semanticsLabel,
      builder: (context, state) {
        final fill = state.active && !selected
            ? theme.colors.hover(theme.colors.secondary)
            : idleFill;
        final radius = theme.style.borderRadius.pill;
        Widget box = Opacity(
          opacity: enabled ? 1 : theme.colors.disabledOpacity,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: fill,
              border: selected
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
