import 'package:flutter/widgets.dart';
import 'package:gui_flutter/l10n/app_localizations.dart';
import 'package:gui_flutter/src/rust/api/settings.dart';
import 'package:gui_flutter/widgets/settings/settings_labels.dart';
import 'package:gui_flutter/widgets/settings/settings_panel.dart';
import 'package:gui_flutter/widgets/settings/settings_segmented_choice.dart';
import 'package:gui_flutter/widgets/settings/settings_segmented_choice_legacy.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// Theme chooser — joined choice with monitor/sun/moon glyphs.
class SettingsThemePicker extends StatelessWidget with SettingsRowControl {
  const new({
    required this.value,
    required this.onChanged,
    this.legacy = false,
    super.key,
  });

  final ThemeSetting value;
  final ValueChanged<ThemeSetting> onChanged;

  /// The first-run setup keeps the older labelled segmented pill.
  final bool legacy;

  static const _options = <ThemeSetting>[
    ThemeSetting.system,
    ThemeSetting.light,
    ThemeSetting.dark,
  ];

  static IconData _icon(ThemeSetting theme) => switch (theme) {
    ThemeSetting.system => LucideIcons.monitor,
    ThemeSetting.light => LucideIcons.sun,
    ThemeSetting.dark => LucideIcons.moon,
  };

  @override
  double get preferredWidth => 320;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    if (legacy) {
      return LegacySettingsSegmentedChoice<ThemeSetting>(
        value: value,
        options: [
          for (final option in _options)
            LegacySettingsSegmentedOption<ThemeSetting>(
              value: option,
              label: themeSettingLabel(l10n, option),
              leading: Icon(_icon(option)),
            ),
        ],
        onChanged: onChanged,
      );
    }
    return SettingsSegmentedChoice<ThemeSetting>(
      value: value,
      options: [
        for (final option in _options)
          SettingsSegmentedOption<ThemeSetting>(
            value: option,
            label: themeSettingLabel(l10n, option),
            leading: Icon(_icon(option)),
          ),
      ],
      onChanged: onChanged,
    );
  }
}
