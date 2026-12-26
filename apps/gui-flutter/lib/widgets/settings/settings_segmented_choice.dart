import 'package:flutter/widgets.dart';
import 'package:gui_flutter/widgets/settings/settings_panel.dart';
import 'package:gui_flutter/widgets/shell/app_tooltip.dart';
import 'package:gui_flutter/widgets/shell/m_tappable.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';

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

  /// Small mark before the label. Drops out when segments get too narrow.
  final Widget? leading;

  /// Label ink override, e.g. the accent palettes' own tone. Falls back to
  /// the theme foreground.
  final Color? labelColor;

  /// Kept for callers that tinted the old selected border; the joined pill
  /// carries selection with the primary tint instead.
  final Color? selectedBorder;

  /// Shows [leading] alone, with [label] as its tooltip and accessible name.
  final bool iconOnly;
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
  });

  final T value;
  final List<SettingsSegmentedOption<T>> options;
  final ValueChanged<T> onChanged;

  /// Preferred width at the right of a settings row.
  final double? width;

  @override
  double get preferredWidth => width ?? 300;

  @override
  Widget build(BuildContext context) {
    if (options.isEmpty) {
      return const SizedBox.shrink();
    }
    final theme = context.theme;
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
        child: cell,
      );
    }
    return cell;
  }
}
