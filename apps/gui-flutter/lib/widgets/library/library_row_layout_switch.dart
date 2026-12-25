import 'package:flutter/widgets.dart';
import 'package:gui_flutter/core/utils/settings_defaults.dart';
import 'package:gui_flutter/widgets/shell/app_tooltip.dart';
import 'package:gui_flutter/widgets/shell/m_tappable.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// Dock layout switch: 44 x 36 segments for Compact, Comfortable and Cards.
///
/// The group looks 36 high but each segment presses across the full 48 high
/// toolbar band. History passes [offerCards] false and gets two segments.
class LibraryRowLayoutSwitch extends StatelessWidget {
  const new({
    required this.selected,
    required this.onSelected,
    this.offerCards = true,
    super.key,
  });

  final LibraryRowDensity selected;
  final ValueChanged<LibraryRowDensity> onSelected;
  final bool offerCards;

  static const double segmentWidth = 44;
  static const double segmentHeight = 36;

  double get width => segmentWidth * (offerCards ? 3 : 2);

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final colors = theme.colors;
    final borderWidth = theme.style.borderWidth;
    final options = <(LibraryRowDensity, IconData, String)>[
      (LibraryRowDensity.compact, LucideIcons.list, 'Compact rows'),
      (LibraryRowDensity.comfortable, LucideIcons.rows3, 'Comfortable rows'),
      if (offerCards)
        (LibraryRowDensity.cards, LucideIcons.layoutGrid, 'Cards'),
    ];
    return SizedBox(
      width: width,
      height: 48,
      child: Stack(
        alignment: Alignment.center,
        children: [
          SizedBox(
            width: width,
            height: segmentHeight,
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: theme.style.borderRadius.pill,
                border: Border.all(color: colors.border, width: borderWidth),
              ),
            ),
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final (density, icon, label) in options)
                _Segment(
                  icon: icon,
                  label: label,
                  selected: density == selected,
                  onPress: () => onSelected(density),
                ),
            ],
          ),
          IgnorePointer(
            child: SizedBox(
              width: width,
              height: segmentHeight,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: theme.style.borderRadius.pill,
                  border: Border.all(color: colors.border, width: borderWidth),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Segment extends StatelessWidget {
  const new({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onPress,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onPress;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final colors = theme.colors;
    return AppTooltip(
      tip: label,
      excludeFromSemantics: true,
      child: MTappable(
        onPress: onPress,
        selected: selected,
        semanticsLabel: label,
        builder: (context, state) {
          final focused = state.focused && !state.disabled;
          final fill = selected
              ? colors.primaryTint
              : state.hovered || state.pressed
              ? theme.hoverWash
              : const Color(0x00000000);
          final visual = SizedBox(
            width: LibraryRowLayoutSwitch.segmentWidth,
            height: LibraryRowLayoutSwitch.segmentHeight,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: fill,
                borderRadius: theme.style.borderRadius.pill,
                border: focused
                    ? Border.all(color: colors.primary, width: 2)
                    : null,
              ),
              child: Center(
                child: Icon(
                  icon,
                  size: 18,
                  color: selected ? colors.primary : colors.mutedForeground,
                ),
              ),
            ),
          );
          return SizedBox(
            width: LibraryRowLayoutSwitch.segmentWidth,
            height: 48,
            child: Center(child: visual),
          );
        },
      ),
    );
  }
}
