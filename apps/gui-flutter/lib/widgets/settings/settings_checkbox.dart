import 'package:flutter/widgets.dart';
import 'package:gui_flutter/widgets/settings/settings_panel.dart';
import 'package:gui_flutter/widgets/shell/mixar_checkbox.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';

/// Left-aligned checkbox row for settings fields and settings-style forms.
///
/// Card/section headers keep a switch instead — see `SettingsHeaderSwitch`.
class SettingsCheckbox extends StatelessWidget {
  const new({
    required this.label,
    required this.value,
    required this.onChanged,
    this.description,
    this.enabled = true,
    super.key,
  });

  final String label;

  /// Optional muted line under [label] explaining what the option does.
  final String? description;
  final bool value;
  final bool enabled;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final labelText = Text(
      label,
      style: theme.typography.body.sm.copyWith(
        color: theme.colors.foreground,
        fontWeight: FontWeight.w600,
      ),
    );
    final description = this.description;
    return ConstrainedBox(
      constraints: BoxConstraints(minHeight: settingsControlHeight()),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: enabled ? () => onChanged(!value) : null,
        child: Align(
          alignment: Alignment.centerLeft,
          heightFactor: 1,
          child: MixarCheckbox(
            value: value,
            enabled: enabled,
            onChanged: onChanged,
            label: description == null
                ? labelText
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 2,
                    children: [
                      labelText,
                      Text(
                        description,
                        style: theme.typography.body.sm.copyWith(
                          color: theme.colors.mutedForeground,
                          height: 1.35,
                        ),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}
