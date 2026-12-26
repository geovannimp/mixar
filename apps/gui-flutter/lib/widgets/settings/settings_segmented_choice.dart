import 'package:flutter/widgets.dart';
import 'package:gui_flutter/core/theme/mixar_style.dart';
import 'package:gui_flutter/widgets/settings/settings_panel.dart';
import 'package:gui_flutter/widgets/shell/app_tooltip.dart';
import 'package:gui_flutter/widgets/shell/m_divider.dart';
import 'package:gui_flutter/widgets/shell/m_tappable.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:hint_kit/hint_kit.dart' show HintTrigger;

/// One cell of a [SettingsSegmentedChoice]: a value, its label, and an
/// optional leading mark (a palette dot, a theme glyph, a waveform preview).
@immutable
class SettingsSegmentedOption<T> {
  const new({
    required this.value,
    required this.label,
    this.description,
    this.leading,
    this.labelColor,
    this.selectedBorder,
    this.iconOnly = false,
  });

  final T value;

  /// Visible cell text. It is also the accessible name unless [description]
  /// adds a longer explanation after it.
  final String label;

  /// Longer explanation read after [label] by assistive tech; the cell itself
  /// shows only the label.
  final String? description;

  /// Small mark before the label. Drops out when cells get too narrow.
  final Widget? leading;

  /// Label ink override, e.g. the accent palettes' own tone. Falls back to
  /// the theme foreground.
  final Color? labelColor;

  /// Border colour for the selected cell in the outlined appearance.
  final Color? selectedBorder;

  /// Shows [leading] alone, with [label] as the tooltip and accessible name.
  final bool iconOnly;
}

/// Visual arrangement of a [SettingsSegmentedChoice].
enum SettingsSegmentedChoiceAppearance {
  /// Joined pill: secondary track, tinted selected cell, primary text.
  joined,

  /// Outlined segmented track with hairlines and a coloured selection border,
  /// preserved for the setup wizard.
  outlined,
}

/// A joined pill of 2–4 choices: 36 high (44 touch), 2 padding, selected part
/// `primaryTint` with `primary` text.
class SettingsSegmentedChoice<T> extends StatelessWidget
    with SettingsRowControl {
  const new({
    required this.value,
    required this.options,
    required this.onChanged,
    super.key,
    this.width,
    this.appearance = SettingsSegmentedChoiceAppearance.joined,
  });

  final T value;
  final List<SettingsSegmentedOption<T>> options;
  final ValueChanged<T> onChanged;

  /// Preferred width at the right of a settings row.
  final double? width;
  final SettingsSegmentedChoiceAppearance appearance;

  @override
  double get preferredWidth => width ?? 300;

  static const _leadingBreakpoint = 96.0;
  static const _minCellWidth = 120.0;
  static const _rowLimit = 5;
  static const _maxGridColumns = 3;

  @override
  Widget build(BuildContext context) {
    if (options.isEmpty) {
      return const SizedBox.shrink();
    }
    final theme = context.theme;
    if (appearance == SettingsSegmentedChoiceAppearance.outlined) {
      return _buildOutlined(theme);
    }
    final height = settingsControlHeight();
    final radius = theme.style.borderRadius.pill;
    return SizedBox(
      height: height,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: theme.colors.secondary,
          border: Border.all(
            color: theme.colors.border,
            width: theme.style.borderWidth,
          ),
          borderRadius: radius,
        ),
        child: Padding(
          padding: const EdgeInsets.all(2),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final option in options)
                Expanded(
                  child: _Segment<T>(
                    option: option,
                    selected: option.value == value,
                    onPress: () => onChanged(option.value),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildOutlined(MixarThemeData theme) {
    return LayoutBuilder(
      builder: (context, constraints) {
        assert(
          constraints.hasBoundedWidth,
          'SettingsSegmentedChoice needs a bounded width for its Expanded '
          'cells.',
        );
        final width = constraints.maxWidth;
        final singleRow =
            options.length <= _rowLimit &&
            width / options.length >= _minCellWidth;
        final columns = singleRow
            ? options.length
            : width >= _maxGridColumns * _minCellWidth
            ? _maxGridColumns
            : width >= 2 * _minCellWidth
            ? 2
            : 1;
        final dividers = columns - 1;
        final cellWidth =
            (width - dividers * theme.style.borderWidth) / columns;
        final inset = cellWidth >= 44 ? 6.0 : 2.0;
        final contentWidth = cellWidth - 2 * inset;
        final showLeading = contentWidth >= _leadingBreakpoint;
        final radius = singleRow
            ? theme.style.borderRadius.pill
            : theme.style.borderRadius.dialog;
        return DecoratedBox(
          decoration: BoxDecoration(
            border: Border.all(
              color: theme.colors.border,
              width: theme.style.borderWidth,
            ),
            borderRadius: radius,
          ),
          child: ClipRRect(
            borderRadius: radius,
            child: singleRow
                ? _outlinedRow(theme, showLeading, inset)
                : _outlinedGrid(theme, showLeading, columns, inset),
          ),
        );
      },
    );
  }

  Widget _outlinedRow(MixarThemeData theme, bool showLeading, double inset) {
    final pill = theme.style.borderRadius.pill;
    BorderRadius? shapeFor(int index) {
      if (options.length == 1) {
        return pill;
      }
      if (index == 0) {
        return BorderRadius.horizontal(left: pill.topLeft);
      }
      if (index == options.length - 1) {
        return BorderRadius.horizontal(right: pill.topRight);
      }
      return null;
    }

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < options.length; i++) ...[
            if (i > 0) _divider(theme, Axis.vertical),
            Expanded(
              child: _outlinedCell(options[i], showLeading, inset, shapeFor(i)),
            ),
          ],
        ],
      ),
    );
  }

  Widget _outlinedGrid(
    MixarThemeData theme,
    bool showLeading,
    int columns,
    double inset,
  ) {
    final rows = (options.length + columns - 1) ~/ columns;
    final lastRow = rows - 1;
    final corner = theme.style.borderRadius.dialog.topLeft;
    BorderRadius? shapeFor(int row, int column, int count) {
      final top = row == 0;
      final bottom = row == lastRow;
      final left = column == 0;
      final right = column == count - 1;
      final shape = BorderRadius.only(
        topLeft: top && left ? corner : Radius.zero,
        topRight: top && right ? corner : Radius.zero,
        bottomLeft: bottom && left ? corner : Radius.zero,
        bottomRight: bottom && right ? corner : Radius.zero,
      );
      return shape == BorderRadius.zero ? null : shape;
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var row = 0; row < rows; row++) ...[
          if (row > 0) _divider(theme, Axis.horizontal),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (
                  var column = 0;
                  column < _rowCount(row, columns);
                  column++
                ) ...[
                  if (column > 0) _divider(theme, Axis.vertical),
                  Expanded(
                    flex: _flex(row, column, columns, rows),
                    child: _outlinedCell(
                      options[row * columns + column],
                      showLeading,
                      inset,
                      shapeFor(row, column, _rowCount(row, columns)),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }

  int _rowCount(int row, int columns) =>
      (options.length - row * columns).clamp(1, columns);

  int _flex(int row, int column, int columns, int rows) {
    if (row != rows - 1) {
      return 1;
    }
    final count = _rowCount(row, columns);
    return column == count - 1 ? columns - (count - 1) : 1;
  }

  Widget _outlinedCell(
    SettingsSegmentedOption<T> option,
    bool showLeading,
    double inset,
    BorderRadius? shape,
  ) {
    return _OutlinedSegment<T>(
      option: option,
      selected: option.value == value,
      showLeading: showLeading,
      borderShape: shape,
      horizontalInset: inset,
      onPress: () => onChanged(option.value),
    );
  }

  Widget _divider(MixarThemeData theme, Axis axis) => MDivider(
    axis: axis,
    padding: EdgeInsets.zero,
    color: theme.colors.border,
  );
}

class _Segment<T> extends StatelessWidget {
  const new({
    required this.option,
    required this.selected,
    required this.onPress,
  });

  final SettingsSegmentedOption<T> option;
  final bool selected;
  final VoidCallback onPress;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final radius = theme.style.borderRadius.pill;
    final leading = option.leading;
    final semanticsLabel = option.description == null
        ? option.label
        : '${option.label}. ${option.description}';
    Widget cell = MTappable(
      onPress: onPress,
      selected: selected,
      semanticsLabel: semanticsLabel,
      builder: (context, state) {
        final fill = selected
            ? theme.colors.primaryTint
            : state.hovered || state.pressed
            ? theme.hoverWash
            : const Color(0x00000000);
        final ink = selected
            ? theme.colors.primary
            : option.labelColor ?? theme.colors.mutedForeground;
        final markInk = selected
            ? theme.colors.primary
            : theme.colors.mutedForeground;
        return DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            borderRadius: radius,
            border: state.focused
                ? Border.all(color: theme.colors.primary, width: 2)
                : null,
          ),
          child: DecoratedBox(
            decoration: BoxDecoration(color: fill, borderRadius: radius),
            child: ExcludeSemantics(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (leading != null) ...[
                        IconTheme.merge(
                          data: IconThemeData(size: 15, color: markInk),
                          child: leading,
                        ),
                        if (!option.iconOnly) const SizedBox(width: 8),
                      ],
                      if (!option.iconOnly)
                        Flexible(
                          child: Text(
                            option.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: theme.typography.body.sm.copyWith(
                              color: ink,
                              fontWeight: selected
                                  ? FontWeight.w600
                                  : FontWeight.w500,
                              height: 1,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
    if (option.iconOnly) {
      cell = AppTooltip(
        tip: option.label,
        excludeFromSemantics: true,
        triggers: const {HintTrigger.hover, HintTrigger.focus},
        child: cell,
      );
    }
    return cell;
  }
}

class _OutlinedSegment<T> extends StatelessWidget {
  const new({
    required this.option,
    required this.selected,
    required this.showLeading,
    required this.borderShape,
    required this.horizontalInset,
    required this.onPress,
  });

  final SettingsSegmentedOption<T> option;
  final bool selected;
  final bool showLeading;
  final BorderRadius? borderShape;
  final double horizontalInset;
  final VoidCallback onPress;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final leading = option.leading;
    final selectionColor = option.selectedBorder ?? theme.colors.primary;
    return MTappable(
      onPress: onPress,
      selected: selected,
      semanticsLabel: option.description == null
          ? option.label
          : '${option.label}. ${option.description}',
      builder: (context, state) {
        final focusColor = selected
            ? selectionColor
            : option.selectedBorder ?? theme.colors.foreground;
        final border = state.focused
            ? Border.all(color: focusColor, width: 2.5)
            : selected
            ? Border.all(color: selectionColor, width: 1.5)
            : null;
        return DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(border: border, borderRadius: borderShape),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: state.hovered || state.pressed
                  ? theme.hoverWash
                  : const Color(0x00000000),
            ),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: theme.style.sizes.height(MixarSize.md),
              ),
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: horizontalInset),
                child: ExcludeSemantics(
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (showLeading && leading != null) ...[
                        IconTheme.merge(
                          data: IconThemeData(
                            size: 14,
                            color: selected
                                ? theme.colors.foreground
                                : theme.colors.mutedForeground,
                          ),
                          child: leading,
                        ),
                        const SizedBox(width: 8),
                      ],
                      Flexible(
                        child: Text(
                          option.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: theme.typography.body.sm.copyWith(
                            color: option.labelColor ?? theme.colors.foreground,
                            fontWeight: selected
                                ? FontWeight.w600
                                : FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
