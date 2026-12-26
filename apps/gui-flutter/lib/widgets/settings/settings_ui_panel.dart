import 'package:flutter/widgets.dart';
import 'package:gui_flutter/core/models/settings_section.dart';
import 'package:gui_flutter/core/utils/settings_defaults.dart';
import 'package:gui_flutter/l10n/app_localizations.dart';
import 'package:gui_flutter/src/rust/api/settings.dart';
import 'package:gui_flutter/widgets/settings/settings_accent_picker.dart';
import 'package:gui_flutter/widgets/settings/settings_header_switch.dart';
import 'package:gui_flutter/widgets/settings/settings_labels.dart';
import 'package:gui_flutter/widgets/settings/settings_panel.dart';
import 'package:gui_flutter/widgets/settings/settings_section_body.dart';
import 'package:gui_flutter/widgets/settings/settings_select.dart';
import 'package:gui_flutter/widgets/settings/settings_theme_picker.dart';

class SettingsUiPanel extends StatelessWidget {
  const new({required this.draft, required this.onChanged, super.key});

  final AppSettings draft;
  final ValueChanged<AppSettings> onChanged;

  static const List<UiLanguageSetting> _languages = UiLanguageSetting.values;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    // The stored flag is "setup done"; the switch asks the opposite question.
    final setupScheduled = !draft.onboardingCompleted;
    return SettingsSectionBody(
      cards: [
        SettingsPanel(
          entries: settingsPanelEntries(SettingsPanelIds.uiChrome),
          children: [
            SettingsRow(
              entry: settingsEntry(SettingsIds.uiLanguage),
              control: SettingsSelect<UiLanguageSetting>(
                value: draft.uiLanguage,
                options: _languages,
                labelBuilder: (value) => uiLanguageSettingLabel(l10n, value),
                onChanged: (language) =>
                    onChanged(copyAppSettings(draft, uiLanguage: language)),
              ),
            ),
            SettingsRow(
              entry: settingsEntry(SettingsIds.uiShowTooltips),
              control: SettingsHeaderSwitch(
                value: draft.showTooltips,
                semanticsLabel: l10n.settingsShowTooltips,
                onChanged: (enabled) =>
                    onChanged(copyAppSettings(draft, showTooltips: enabled)),
              ),
            ),
          ],
        ),
        SettingsPanel(
          entries: settingsPanelEntries(SettingsPanelIds.uiTheme),
          children: [
            SettingsRow(
              entry: settingsEntry(SettingsIds.uiTheme),
              control: SettingsThemePicker(
                value: draft.theme,
                onChanged: (theme) =>
                    onChanged(copyAppSettings(draft, theme: theme)),
              ),
            ),
            SettingsRow(
              entry: settingsEntry(SettingsIds.uiAccent),
              control: SettingsAccentPicker(
                value: draft.accentPalette,
                onChanged: (palette) =>
                    onChanged(copyAppSettings(draft, accentPalette: palette)),
              ),
            ),
          ],
        ),
        SettingsPanel(
          entries: settingsPanelEntries(SettingsPanelIds.uiOnboarding),
          children: [
            SettingsRow(
              entry: settingsEntry(SettingsIds.uiOnboarding),
              control: SettingsHeaderSwitch(
                value: setupScheduled,
                semanticsLabel: l10n.settingsUiOnboardingNextRun,
                onChanged: (scheduled) => onChanged(
                  copyAppSettings(draft, onboardingCompleted: !scheduled),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
