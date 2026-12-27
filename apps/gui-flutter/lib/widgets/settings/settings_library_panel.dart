import 'package:flutter/widgets.dart';
import 'package:gui_flutter/core/models/settings_section.dart';
import 'package:gui_flutter/core/utils/key_format.dart';
import 'package:gui_flutter/core/utils/library_row_fields.dart';
import 'package:gui_flutter/core/utils/settings_defaults.dart';
import 'package:gui_flutter/l10n/app_localizations.dart';
import 'package:gui_flutter/src/rust/api/settings.dart';
import 'package:gui_flutter/widgets/settings/settings_checkbox_grid.dart';
import 'package:gui_flutter/widgets/settings/settings_header_switch.dart';
import 'package:gui_flutter/widgets/settings/settings_panel.dart';
import 'package:gui_flutter/widgets/settings/settings_section_body.dart';
import 'package:gui_flutter/widgets/settings/settings_segmented_choice.dart';
import 'package:gui_flutter/widgets/settings/settings_select.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';

class SettingsLibraryPanel extends StatelessWidget {
  const new({required this.draft, required this.onChanged, super.key});

  final AppSettings draft;
  final ValueChanged<AppSettings> onChanged;

  static const _stemsFormats = ['opus', 'flac'];
  static const _keyDisplayModes = KeyDisplayModeSetting.values;
  static const _keyColorModes = KeyColorModeSetting.values;

  static String _normalizedStemsFormat(String format) =>
      _stemsFormats.contains(format) ? format : 'opus';

  static String _normalizedStemsModel(String model) =>
      kStemModels.contains(model) ? model : kDefaultStemModel;

  static String _normalizedStemsScnetOverlap(String overlap) =>
      kStemsScnetOverlaps.contains(overlap)
      ? overlap
      : kDefaultStemsScnetOverlap;

  static String _stemsModelLabel(String model) => switch (model) {
    kScnetStemModel => 'SCNet (int8)',
    _ => 'HTDemucs',
  };

  static String _stemsScnetOverlapLabel(AppLocalizations l10n, String value) =>
      switch (value) {
        '50' => l10n.settingsLibraryStemOverlapFast,
        _ => l10n.settingsLibraryStemOverlapHigh,
      };

  static String _keyDisplayLabel(
    AppLocalizations l10n,
    KeyDisplayModeSetting mode,
  ) => switch (mode) {
    KeyDisplayModeSetting.musical => l10n.settingsLibraryKeyDisplayMusical,
    KeyDisplayModeSetting.camelot => l10n.settingsLibraryKeyDisplayCamelot,
  };

  static String _keyDisplaySubtitle(
    AppLocalizations l10n,
    KeyDisplayModeSetting mode,
  ) => switch (mode) {
    KeyDisplayModeSetting.musical =>
      l10n.settingsLibraryKeyDisplayMusicalSubtitle,
    KeyDisplayModeSetting.camelot =>
      l10n.settingsLibraryKeyDisplayCamelotSubtitle,
  };

  static String _keyColorLabel(
    AppLocalizations l10n,
    KeyColorModeSetting mode,
  ) => switch (mode) {
    KeyColorModeSetting.off => l10n.settingsLibraryKeyColorOff,
    KeyColorModeSetting.absolute => l10n.settingsLibraryKeyColorAbsolute,
    KeyColorModeSetting.harmonic => l10n.settingsLibraryKeyColorHarmonic,
  };

  static String _keyColorSubtitle(
    AppLocalizations l10n,
    KeyColorModeSetting mode,
  ) => switch (mode) {
    KeyColorModeSetting.off => l10n.settingsLibraryKeyColorOffSubtitle,
    KeyColorModeSetting.absolute =>
      l10n.settingsLibraryKeyColorAbsoluteSubtitle,
    KeyColorModeSetting.harmonic =>
      l10n.settingsLibraryKeyColorHarmonicSubtitle,
  };

  static String _stemsFormatLabel(AppLocalizations l10n, String format) =>
      switch (format) {
        'flac' => l10n.settingsLibraryStemFlac,
        _ => l10n.settingsLibraryStemOpus,
      };

  static String _rowFieldLabel(
    AppLocalizations l10n,
    LibraryRowFieldSetting field,
  ) => libraryRowFieldLabel(l10n, field);

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;

    return SettingsSectionBody(
      cards: [
        SettingsPanel(
          entries: settingsPanelEntries(SettingsPanelIds.libraryTags),
          children: [
            SettingsRow(
              entry: settingsEntry(SettingsIds.libraryFileTags),
              control: SettingsHeaderSwitch(
                value: draft.tagWriteBack,
                semanticsLabel: l10n.settingsLibraryTagWriteBack,
                onChanged: (enabled) =>
                    onChanged(copyAppSettings(draft, tagWriteBack: enabled)),
              ),
            ),
          ],
        ),
        SettingsPanel(
          entries: settingsPanelEntries(SettingsPanelIds.libraryKey),
          children: [
            SettingsRow(entry: settingsEntry(SettingsIds.libraryKey)),
            SettingsRow(
              entry: settingsEntry(SettingsIds.libraryKeyDisplay),
              isTopic: false,
              control: SettingsSegmentedChoice<KeyDisplayModeSetting>(
                value: draft.keyDisplayMode,
                width: 300,
                options: [
                  for (final mode in _keyDisplayModes)
                    SettingsSegmentedOption<KeyDisplayModeSetting>(
                      value: mode,
                      label: _keyDisplayLabel(l10n, mode),
                      description: _keyDisplaySubtitle(l10n, mode),
                      leading: _KeyDisplayPreview(mode: mode),
                    ),
                ],
                onChanged: (m) =>
                    onChanged(copyAppSettings(draft, keyDisplayMode: m)),
              ),
            ),
            SettingsRow(
              entry: settingsEntry(SettingsIds.libraryKeyColor),
              isTopic: false,
              control: SettingsSelect(
                dialogTitle: l10n.settingsLibraryKeyColorMode,
                value: draft.keyColorMode,
                options: _keyColorModes,
                labelBuilder: (mode) => _keyColorLabel(l10n, mode),
                subtitleBuilder: (mode) => _keyColorSubtitle(l10n, mode),
                onChanged: (m) =>
                    onChanged(copyAppSettings(draft, keyColorMode: m)),
              ),
            ),
          ],
        ),
        SettingsPanel(
          entries: settingsPanelEntries(SettingsPanelIds.libraryList),
          children: [
            SettingsRow(entry: settingsEntry(SettingsIds.libraryList)),
            SettingsRow(
              entry: settingsEntry(SettingsIds.libraryDimPlayed),
              isTopic: false,
              control: SettingsHeaderSwitch(
                value: draft.dimPlayedTracks,
                semanticsLabel: l10n.settingsLibraryDimPlayedTracks,
                onChanged: (enabled) =>
                    onChanged(copyAppSettings(draft, dimPlayedTracks: enabled)),
              ),
            ),
            SettingsRow(
              entry: settingsEntry(SettingsIds.libraryTrackLayout),
              isTopic: false,
              control: SettingsSelect<LibraryRowDensitySetting>(
                dialogTitle: l10n.settingsLibraryTrackRowLayout,
                value: draft.libraryRowDensity,
                options: const [
                  LibraryRowDensitySetting.comfortable,
                  LibraryRowDensitySetting.compact,
                  LibraryRowDensitySetting.cards,
                ],
                labelBuilder: (mode) => switch (mode) {
                  LibraryRowDensitySetting.compact =>
                    l10n.settingsLibraryRowCompact,
                  LibraryRowDensitySetting.comfortable =>
                    l10n.settingsLibraryRowComfortable,
                  LibraryRowDensitySetting.cards =>
                    l10n.settingsLibraryRowCards,
                },
                subtitleBuilder: (mode) => switch (mode) {
                  LibraryRowDensitySetting.compact =>
                    l10n.settingsLibraryRowCompactSubtitle,
                  LibraryRowDensitySetting.comfortable =>
                    l10n.settingsLibraryRowComfortableSubtitle,
                  LibraryRowDensitySetting.cards =>
                    l10n.settingsLibraryRowCardsSubtitle,
                },
                onChanged: (mode) =>
                    onChanged(copyAppSettings(draft, libraryRowDensity: mode)),
              ),
            ),
          ],
        ),
        SettingsPanel(
          entries: settingsPanelEntries(SettingsPanelIds.libraryVisibleFields),
          children: [
            SettingsRow(entry: settingsEntry(SettingsIds.libraryVisibleFields)),
            LayoutBuilder(
              builder: (context, constraints) => Padding(
                padding: const EdgeInsets.fromLTRB(
                  kSettingsRowSideInset,
                  12,
                  kSettingsRowSideInset,
                  12,
                ),
                child: SettingsCheckboxGrid(
                  columns: constraints.maxWidth < kSettingsRowWrapBreakpoint
                      ? 2
                      : 3,
                  options: [
                    for (final field in LibraryRowFieldSetting.values)
                      SettingsCheckboxGridOption(
                        label: _rowFieldLabel(l10n, field),
                        value: draft.libraryRowFields.contains(field),
                        onChanged: (shown) => onChanged(
                          copyAppSettings(
                            draft,
                            libraryRowFields: toggleLibraryRowField(
                              draft.libraryRowFields,
                              field,
                              shown: shown,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
        SettingsPanel(
          entries: settingsPanelEntries(SettingsPanelIds.libraryStems),
          children: [
            SettingsRow(entry: settingsEntry(SettingsIds.libraryStems)),
            SettingsRow(
              entry: settingsEntry(SettingsIds.libraryStemModel),
              isTopic: false,
              control: SettingsSelect<String>(
                dialogTitle: l10n.settingsLibraryStemModel,
                value: _normalizedStemsModel(draft.stemsModel),
                options: kStemModels,
                labelBuilder: _stemsModelLabel,
                onChanged: (v) =>
                    onChanged(copyAppSettings(draft, stemsModel: v)),
              ),
            ),
            if (_normalizedStemsModel(draft.stemsModel) == kScnetStemModel)
              SettingsRow(
                entry: settingsEntry(SettingsIds.libraryStemOverlap),
                isTopic: false,
                control: SettingsSelect<String>(
                  dialogTitle: l10n.settingsLibraryStemOverlap,
                  value: _normalizedStemsScnetOverlap(draft.stemsScnetOverlap),
                  options: kStemsScnetOverlaps,
                  labelBuilder: (v) => _stemsScnetOverlapLabel(l10n, v),
                  onChanged: (v) =>
                      onChanged(copyAppSettings(draft, stemsScnetOverlap: v)),
                ),
              ),
            SettingsRow(
              entry: settingsEntry(SettingsIds.libraryStemFormat),
              isTopic: false,
              control: SettingsSelect<String>(
                dialogTitle: l10n.settingsLibraryStemFormat,
                value: _normalizedStemsFormat(draft.stemsFormat),
                options: _stemsFormats,
                labelBuilder: (format) => _stemsFormatLabel(l10n, format),
                onChanged: (v) =>
                    onChanged(copyAppSettings(draft, stemsFormat: v)),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// The same key in each notation: `Am` for musical, `8A` for Camelot.
class _KeyDisplayPreview extends StatelessWidget {
  const new({required this.mode});

  final KeyDisplayModeSetting mode;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final label = formatDeckKey(
      '8A',
      mode == KeyDisplayModeSetting.musical
          ? KeyDisplayMode.musical
          : KeyDisplayMode.camelot,
    );
    return Center(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: theme.colors.muted,
          borderRadius: BorderRadius.circular(4),
          border: Border.all(color: theme.colors.border),
        ),
        child: Text(
          label,
          style: theme.typography.body.xs.copyWith(
            color: theme.colors.foreground,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}
