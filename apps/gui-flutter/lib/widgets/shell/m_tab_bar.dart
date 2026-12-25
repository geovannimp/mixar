import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:gui_flutter/widgets/shell/m_tab_header.dart';
import 'package:gui_flutter/widgets/shell/m_tabs.dart';
import 'package:gui_flutter/widgets/shell/m_tappable.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';

class MTabBar extends StatelessWidget {
  const new({
    required this.direction,
    required this.expands,
    required this.current,
    required this.children,
    required this.onSelect,
    required this.theme,
    super.key,
    this.barBottomBorder,
    this.verticalBarOnRight = false,
    this.verticalBarBorder = true,
    this.verticalBarBackgroundColor,
    this.circularIndicator = false,
    this.verticalBarButtonSize,
    this.verticalBarIconSize = 18,
  });

  final Axis direction;
  final bool expands;
  final int current;
  final List<MTabEntry> children;
  final ValueChanged<int> onSelect;
  final MixarThemeData theme;
  final BorderSide? barBottomBorder;

  /// A vertical bar paints its hairline on the left when the rail sits on the
  /// right of the content.
  final bool verticalBarOnRight;

  /// Whether a vertical bar paints its trailing hairline at all.
  final bool verticalBarBorder;

  /// Fill behind a vertical bar; null keeps the muted bar fill.
  final Color? verticalBarBackgroundColor;

  /// Paints the expanded selected indicator as a centered circle instead of the
  /// full-slot rounded square.
  final bool circularIndicator;

  /// Round vertical rail buttons of this size, evenly spaced over the height.
  final double? verticalBarButtonSize;

  /// Icon size inside the round vertical rail buttons.
  final double verticalBarIconSize;

  static const _slideDuration = Duration(milliseconds: 300);

  @override
  Widget build(BuildContext context) {
    final horizontal = direction == Axis.horizontal;
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : _slideDuration;
    final roundButtonSize = horizontal ? null : verticalBarButtonSize;

    final headers = <Widget>[
      for (var i = 0; i < children.length; i++)
        MTabHeader(
          selected: i == current,
          expands: expands,
          onPress: () => onSelect(i),
          theme: theme,
          // Sliding chip paints selection when expands; otherwise paint on the header.
          paintSelected: !expands,
          child: children[i].label,
        ),
    ];

    final labels = horizontal
        ? Row(children: headers)
        : Column(children: headers);

    List<Widget> roundButtons() => [
      for (var i = 0; i < children.length; i++)
        _RoundTabButton(
          selected: i == current,
          onPress: () => onSelect(i),
          theme: theme,
          size: roundButtonSize!,
          iconSize: verticalBarIconSize,
          child: children[i].label,
        ),
    ];

    final strip = roundButtonSize != null
        ? LayoutBuilder(
            builder: (context, constraints) {
              final total = children.length * roundButtonSize;
              final buttons = roundButtons();
              if (constraints.hasBoundedHeight &&
                  constraints.maxHeight < total) {
                return Center(
                  child: SizedBox(
                    width: roundButtonSize,
                    height: constraints.maxHeight,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: buttons,
                      ),
                    ),
                  ),
                );
              }
              return Column(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: buttons,
              );
            },
          )
        : expands
        ? Stack(
            children: [
              Positioned.fill(
                child: AnimatedAlign(
                  duration: duration,
                  curve: Curves.easeInOut,
                  alignment: _slotAlignment(
                    current,
                    children.length,
                    horizontal,
                  ),
                  child: FractionallySizedBox(
                    widthFactor: horizontal ? 1 / children.length : 1,
                    heightFactor: horizontal ? 1 : 1 / children.length,
                    child: _buildIndicator(
                      decoration: BoxDecoration(
                        // Soft teal — same [selection] as library rows / menus.
                        color: theme.colors.selection,
                        shape: circularIndicator
                            ? BoxShape.circle
                            : BoxShape.rectangle,
                        borderRadius: circularIndicator
                            ? null
                            : theme.style.borderRadius.md,
                      ),
                      circular: circularIndicator,
                    ),
                  ),
                ),
              ),
              labels,
            ],
          )
        : labels;

    // Only paint sides that should actually show. Fill-matched "flush" borders
    // used to cover the selected chip in the bar's own muted colour and read as
    // a 1px gap between the selection wash and the bar edge.
    //
    // Horizontal bars expose [barBottomBorder]; vertical bars paint a hairline
    // on the trailing edge to separate the rail from content. The hairline is
    // the solid border token, so it matches every other border in the shell.
    final hairline = BorderSide(
      color: theme.colors.border,
      width: theme.style.borderWidth,
    );
    // Force the theme hairline on a caller's bottom border: the width is part
    // of the bar's alignment contract, so a wider side would misalign the rows.
    final bottom = barBottomBorder?.copyWith(width: theme.style.borderWidth);
    final border = Border(
      right: !verticalBarBorder || horizontal || verticalBarOnRight
          ? BorderSide.none
          : hairline,
      left: !verticalBarBorder || horizontal || !verticalBarOnRight
          ? BorderSide.none
          : hairline,
      bottom: horizontal ? (bottom ?? BorderSide.none) : BorderSide.none,
    );
    // Foreground so the hairline stays above the selected chip instead of
    // being covered by it (DecoratedBox under-fill).
    return Container(
      key: kMTabBarKey,
      decoration: BoxDecoration(
        color: verticalBarBackgroundColor ?? theme.colors.muted,
      ),
      foregroundDecoration: BoxDecoration(border: border),
      child: strip,
    );
  }

  /// Selected indicator shared by the square and circular styles.
  static Widget _buildIndicator({
    required BoxDecoration decoration,
    required bool circular,
  }) {
    Widget indicator(double? diameter) {
      final box = DecoratedBox(
        key: const ValueKey('m-tabs-indicator'),
        decoration: decoration,
      );
      if (diameter == null) {
        return box;
      }
      return Center(
        child: SizedBox.square(dimension: diameter, child: box),
      );
    }

    if (!circular) {
      return indicator(null);
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final shortest = math.min(constraints.maxWidth, constraints.maxHeight);
        final diameter = math
            .min(kMTabHeaderMinSize, shortest - 8)
            .clamp(0.0, double.infinity);
        return indicator(diameter);
      },
    );
  }

  /// Slot centers for equal-sized tabs: [Alignment] x/y in \[-1, 1\].
  static Alignment _slotAlignment(int index, int count, bool horizontal) {
    if (count <= 1) {
      return Alignment.center;
    }
    final t = -1.0 + (2.0 * index) / (count - 1);
    return horizontal ? Alignment(t, 0) : Alignment(0, t);
  }
}

/// Round icon button used by the deck tool rail: selected fills with
/// `primaryTint` and takes the `primary` icon, unselected stays transparent
/// with the muted icon.
class _RoundTabButton extends StatelessWidget {
  const new({
    required this.selected,
    required this.onPress,
    required this.theme,
    required this.size,
    required this.iconSize,
    required this.child,
  });

  final bool selected;
  final VoidCallback onPress;
  final MixarThemeData theme;
  final double size;
  final double iconSize;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final foreground = selected
        ? theme.colors.primary
        : theme.colors.mutedForeground;
    return MTappable(
      selected: selected,
      onPress: onPress,
      builder: (context, state) {
        final baseFill = selected
            ? theme.colors.primaryTint
            : const Color(0x00000000);
        final fill = state.hovered || state.pressed
            ? Color.alphaBlend(theme.hoverWash, baseFill)
            : baseFill;
        final focused = state.focused && !state.disabled;
        return SizedBox.square(
          dimension: size,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: fill,
              shape: BoxShape.circle,
              border: focused
                  ? Border.all(
                      color: theme.colors.primary,
                      width: theme.style.borderWidth * 2,
                    )
                  : null,
            ),
            child: Center(
              child: IconTheme.merge(
                data: IconThemeData(color: foreground, size: iconSize),
                child: DefaultTextStyle.merge(
                  style: theme.typography.body.sm.copyWith(
                    fontWeight: FontWeight.w500,
                    color: foreground,
                  ),
                  child: child,
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Identifies the tab bar's painted surface, so callers and tests can find it
/// without matching on its fill colour (which is shared with other tokens).
const kMTabBarKey = ValueKey<String>('mTabsBar');
