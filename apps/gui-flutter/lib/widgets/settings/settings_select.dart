import 'package:flutter/widgets.dart';
import 'package:gui_flutter/core/theme/mixar_style.dart';
import 'package:gui_flutter/widgets/settings/settings_panel.dart';
import 'package:gui_flutter/widgets/shell/mixar_select.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';

/// Visual treatment of a [SettingsSelect].
enum SettingsSelectAppearance {
  /// Settings row pill: secondary/secondary fill, 1px border, 36/44 high.
  settings,

  /// Plain filled select used by the setup wizard, preserving its old look.
  plain,
}

class SettingsSelect<T> extends StatelessWidget with SettingsRowControl {
  const new({
    required this.value,
    required this.options,
    required this.labelBuilder,
    required this.onChanged,
    super.key,
    this.subtitleBuilder,
    this.enabled = true,
    this.dialogTitle,
    this.width = 220,
    this.leadingBuilder,
    this.appearance = SettingsSelectAppearance.settings,
  });

  final T value;
  final List<T> options;
  final String Function(T value) labelBuilder;
  final String? Function(T value)? subtitleBuilder;
  final ValueChanged<T> onChanged;
  final bool enabled;

  /// Width at the right of its row (220 general, 300 for device names).
  final double width;

  /// Optional leading glyph inside each option.
  final Widget? Function(T value)? leadingBuilder;

  /// Title for the mobile dialog picker (usually the field label).
  final String? dialogTitle;
  final SettingsSelectAppearance appearance;

  @override
  double get preferredWidth => width;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final plain = appearance == SettingsSelectAppearance.plain;
    return MixarSelect<T>(
      value: value,
      options: options,
      labelBuilder: labelBuilder,
      subtitleBuilder: subtitleBuilder,
      optionLeadingBuilder: leadingBuilder,
      onChanged: onChanged,
      enabled: enabled,
      dialogTitle: dialogTitle,
      size: plain ? MixarSize.md : settingsButtonSize(),
      height: plain ? null : settingsControlHeight(),
      borderRadius: plain ? null : theme.style.borderRadius.pill,
      borderColor: plain ? null : theme.colors.border,
    );
  }
}
