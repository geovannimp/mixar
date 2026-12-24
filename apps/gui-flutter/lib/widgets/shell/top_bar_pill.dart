import 'package:flutter/widgets.dart';
import 'package:gui_flutter/widgets/shell/app_tooltip.dart';
import 'package:gui_flutter/widgets/shell/m_tappable.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';

/// Painted pill height inside the app bar: 32 on the 40-high desktop bar and
/// 36 on the 48-high touch bar.
double headerButtonHeightFor(double barHeight) => barHeight >= 48 ? 36 : 32;

/// One full-height press target for a top-bar pill.
///
/// The hit area spans the whole bar while the painted pill keeps the shorter
/// visible height. Child builders receive the pill's resolved foreground so
/// icon and label colours follow the theme tokens in every state.
class TopBarPill extends StatelessWidget {
  const new({
    required this.pressHeight,
    required this.visualHeight,
    required this.onPress,
    required this.semanticsLabel,
    required this.builder,
    this.width,
    this.selected = false,
    this.outlined = true,
    this.fill,
    this.selectedFill,
    this.borderColor,
    this.idleForeground,
    this.selectedForeground,
    this.padding = EdgeInsets.zero,
    this.focusNode,
    this.tooltip,
    this.tooltipDescription,
    super.key,
  });

  final double pressHeight;
  final double visualHeight;
  final VoidCallback? onPress;
  final String semanticsLabel;
  final Widget Function(BuildContext context, Color foreground) builder;
  final double? width;
  final bool selected;
  final bool outlined;
  final Color? fill;
  final Color? selectedFill;
  final Color? borderColor;
  final Color? idleForeground;
  final Color? selectedForeground;
  final EdgeInsetsGeometry padding;
  final FocusNode? focusNode;
  final String? tooltip;
  final String? tooltipDescription;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final enabled = onPress != null;
    final idleFg = idleForeground ?? theme.colors.secondaryForeground;
    final litFg = selectedForeground ?? theme.colors.primary;
    final foreground = selected
        ? (enabled ? litFg : theme.colors.disable(litFg))
        : (enabled ? idleFg : theme.colors.disable(idleFg));
    Widget pill = MTappable(
      onPress: onPress,
      selected: selected,
      semanticsLabel: semanticsLabel,
      focusNode: focusNode,
      builder: (context, state) {
        final idle = fill ?? const Color(0x00000000);
        final activeFill = state.active && !selected
            ? (fill == null ? theme.hoverWash : theme.colors.hover(idle))
            : idle;
        final background = selected
            ? (selectedFill ?? theme.colors.primaryTint)
            : activeFill;
        final radius = theme.style.borderRadius.pill;
        Widget box = Opacity(
          opacity: enabled ? 1 : theme.colors.disabledOpacity,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: background,
              border: selected || !outlined
                  ? null
                  : Border.all(
                      color: borderColor ?? theme.colors.border,
                      width: theme.style.borderWidth,
                    ),
              borderRadius: radius,
            ),
            child: SizedBox(
              width: width,
              height: visualHeight,
              child: Center(
                child: Padding(
                  padding: padding,
                  child: DefaultTextStyle(
                    style: theme.typography.body.sm.copyWith(
                      color: foreground,
                      fontWeight: FontWeight.w600,
                      height: 1,
                    ),
                    child: IconTheme.merge(
                      data: IconThemeData(color: foreground, size: 16),
                      child: builder(context, foreground),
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
        return SizedBox(
          height: pressHeight,
          child: Center(widthFactor: 1, heightFactor: 1, child: box),
        );
      },
    );
    final tip = tooltip;
    if (tip != null) {
      pill = AppTooltip(tip: tip, description: tooltipDescription, child: pill);
    }
    return pill;
  }
}
