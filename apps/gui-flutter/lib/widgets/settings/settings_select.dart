import 'package:flutter/widgets.dart';
import 'package:gui_flutter/widgets/settings/settings_panel.dart';
import 'package:gui_flutter/widgets/shell/mixar_select.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';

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
    this.legacy = false,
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

  /// Preserve the setup wizard's old select styling.
  final bool legacy;

  @override
  double get preferredWidth => width;

  @override
  Widget build(BuildContext context) {
    if (legacy) {
      return MixarSelect<T>(
        value: value,
        options: options,
        labelBuilder: labelBuilder,
        subtitleBuilder: subtitleBuilder,
        onChanged: onChanged,
        enabled: enabled,
        dialogTitle: dialogTitle,
      );
    }
    final theme = context.theme;
    return MixarSelect<T>(
      value: value,
      options: options,
      labelBuilder: labelBuilder,
      subtitleBuilder: subtitleBuilder,
      optionLeadingBuilder: leadingBuilder,
      onChanged: onChanged,
      enabled: enabled,
      dialogTitle: dialogTitle,
      size: settingsButtonSize(),
      height: settingsControlHeight(),
      borderRadius: theme.style.borderRadius.pill,
      borderColor: theme.colors.border,
    );
  }
}
