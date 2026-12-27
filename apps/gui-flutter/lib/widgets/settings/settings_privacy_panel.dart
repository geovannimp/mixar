import 'package:flutter/widgets.dart';
import 'package:gui_flutter/core/models/settings_section.dart';
import 'package:gui_flutter/core/utils/settings_defaults.dart';
import 'package:gui_flutter/l10n/app_localizations.dart';
import 'package:gui_flutter/src/rust/api/settings.dart';
import 'package:gui_flutter/widgets/settings/settings_header_switch.dart';
import 'package:gui_flutter/widgets/settings/settings_panel.dart';
import 'package:gui_flutter/widgets/settings/settings_section_body.dart';

class SettingsPrivacyPanel extends StatelessWidget {
  const new({required this.draft, required this.onChanged, super.key});

  final AppSettings draft;
  final ValueChanged<AppSettings> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return SettingsSectionBody(
      cards: [
        SettingsPanel(
          entries: settingsPanelEntries(SettingsPanelIds.privacyAnalytics),
          children: [
            SettingsRow(
              entry: settingsEntry(SettingsIds.privacyAnalytics),
              control: SettingsHeaderSwitch(
                value: draft.analyticsEnabled,
                semanticsLabel: l10n.settingsAnalyticsToggle,
                onChanged: (enabled) => onChanged(
                  copyAppSettings(draft, analyticsEnabled: enabled),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
