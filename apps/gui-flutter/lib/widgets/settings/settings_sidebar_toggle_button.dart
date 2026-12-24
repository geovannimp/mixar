import 'package:flutter/widgets.dart';
import 'package:gui_flutter/widgets/shell/app_tooltip.dart';
import 'package:gui_flutter/widgets/shell/m_tappable.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:hint_kit/hint_kit.dart';

const double kSettingsSidebarTogglePressSize = 44;

/// Round button that collapses or expands the settings menu.
class SettingsSidebarToggleButton extends StatelessWidget {
  const new({
    required this.tooltip,
    required this.icon,
    required this.onPress,
    this.visualSize = 28,
    this.hitSize = kSettingsSidebarTogglePressSize,
    this.iconSize = 16,
    this.iconColor,
    this.focusNode,
    super.key,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback onPress;
  final double visualSize;
  final double hitSize;
  final double iconSize;
  final Color? iconColor;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final colors = theme.colors;
    return AppTooltip(
      tip: tooltip,
      triggers: const {HintTrigger.hover, HintTrigger.focus},
      excludeFromSemantics: true,
      child: SizedBox(
        width: hitSize,
        height: hitSize,
        child: MTappable(
          semanticsLabel: tooltip,
          focusNode: focusNode,
          onPress: onPress,
          builder: (context, state) {
            final focused = state.focused;
            final fill = state.hovered || state.pressed
                ? colors.hover(colors.card)
                : colors.card;
            return Center(
              child: SizedBox(
                width: visualSize,
                height: visualSize,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: fill,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: focused ? colors.primary : colors.border,
                      width: focused ? 2 : 1,
                    ),
                  ),
                  child: Center(
                    child: Icon(
                      icon,
                      size: iconSize,
                      color: iconColor ?? colors.foreground,
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
