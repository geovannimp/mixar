import 'package:flutter/widgets.dart';
import 'package:gui_flutter/widgets/settings/settings_panel.dart';
import 'package:gui_flutter/widgets/shell/mixar_switch.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';

/// 42×24 settings switch, kept at the right of its row.
///
/// The visual track stays 42×24; the widget reserves the settings control
/// height (36 desktop, 44 touch) so touch targets reach 44 high and rows stay
/// vertically aligned. [compact] keeps the setup wizard's 23-high switch.
class SettingsHeaderSwitch extends StatelessWidget with SettingsRowControl {
  const new({
    required this.value,
    required this.onChanged,
    super.key,
    this.semanticsLabel,
    this.enabled = true,
    this.compact = false,
  });

  final bool value;
  final ValueChanged<bool> onChanged;
  final String? semanticsLabel;

  /// Keep the visual switch but refuse interaction (a gated capability).
  final bool enabled;

  /// Keep the setup wizard's compact 23-high switch sizing.
  final bool compact;

  @override
  bool get staysTrailing => true;

  @override
  bool get fillsWidth => false;

  @override
  Widget build(BuildContext context) {
    if (compact) {
      return SizedBox(
        height: 23,
        child: FittedBox(
          child: MixarSwitch(
            value: value,
            onChanged: onChanged,
            enabled: enabled,
            semanticsLabel: semanticsLabel,
          ),
        ),
      );
    }
    final theme = context.theme;
    return SizedBox(
      width: 42,
      height: settingsControlHeight(),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: enabled ? () => onChanged(!value) : null,
        child: Center(
          child: MixarSwitch(
            value: value,
            onChanged: onChanged,
            enabled: enabled,
            semanticsLabel: semanticsLabel,
            width: 42,
            height: 24,
            margin: 3,
            thumbColor: value
                ? theme.colors.primaryTint
                : theme.colors.foreground,
            uncheckedTrackColor: theme.colors.border,
            checkedTrackColor: theme.colors.primary,
          ),
        ),
      ),
    );
  }
}
