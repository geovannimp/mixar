import 'package:flutter/widgets.dart';
import 'package:gui_flutter/core/models/settings_section.dart';
import 'package:gui_flutter/core/utils/settings_defaults.dart';
import 'package:gui_flutter/core/utils/ui_layout.dart';
import 'package:gui_flutter/l10n/app_localizations.dart';
import 'package:gui_flutter/src/rust/api/settings.dart';
import 'package:gui_flutter/widgets/settings/settings_header_switch.dart';
import 'package:gui_flutter/widgets/settings/settings_labels.dart';
import 'package:gui_flutter/widgets/settings/settings_panel.dart';
import 'package:gui_flutter/widgets/settings/settings_preview_block.dart';
import 'package:gui_flutter/widgets/settings/settings_section_body.dart';
import 'package:gui_flutter/widgets/settings/settings_segmented_choice.dart';
import 'package:gui_flutter/widgets/settings/settings_select.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';

/// Settings → Layout: which mixer panels are visible, where the waveform sits,
/// and how the library opens.
class SettingsLayoutPanel extends StatelessWidget {
  const new({required this.draft, required this.onChanged, super.key});

  final AppSettings draft;
  final ValueChanged<AppSettings> onChanged;

  static String _presetLabel(AppLocalizations l10n, LayoutPreset preset) =>
      switch (preset) {
        LayoutPreset.desktop => l10n.settingsLayoutPresetDesktop,
        LayoutPreset.tablet => l10n.settingsLayoutPresetTablet,
        LayoutPreset.mobile => l10n.settingsLayoutPresetMobile,
        LayoutPreset.custom => l10n.settingsLayoutPresetCustom,
      };

  static String _positionLabel(
    AppLocalizations l10n,
    WaveformPositionSetting value,
  ) => switch (value) {
    WaveformPositionSetting.top => l10n.settingsLayoutWaveformTop,
    WaveformPositionSetting.middleHorizontal =>
      l10n.settingsLayoutWaveformMiddleHorizontal,
    WaveformPositionSetting.middleVertical =>
      l10n.settingsLayoutWaveformMiddleVertical,
    WaveformPositionSetting.bottom => l10n.settingsLayoutWaveformBottom,
  };

  static String _drawerSideLabel(
    AppLocalizations l10n,
    LibraryDrawerSideSetting side,
  ) => switch (side) {
    LibraryDrawerSideSetting.left => l10n.settingsLayoutLibraryDrawerLeft,
    LibraryDrawerSideSetting.right => l10n.settingsLayoutLibraryDrawerRight,
    LibraryDrawerSideSetting.top => l10n.settingsLayoutLibraryDrawerTop,
    LibraryDrawerSideSetting.bottom => l10n.settingsLayoutLibraryDrawerBottom,
  };

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final preset = layoutPresetFor(draft);
    final centeredWaveform =
        draft.showWaveform &&
        (draft.waveformPosition == WaveformPositionSetting.middleHorizontal ||
            draft.waveformPosition == WaveformPositionSetting.middleVertical);
    final hasCrossfader = draft.showMixer || centeredWaveform;
    return SettingsSectionBody(
      cards: [
        SettingsPanel(
          entries: settingsPanelEntries('layout.preset'),
          children: [
            SettingsRow(
              entry: settingsEntry(SettingsIds.layoutPreset),
              descriptionOverride: preset == LayoutPreset.custom
                  ? l10n.settingsLayoutPresetCustomSubtitle
                  : null,
              control: SettingsSegmentedChoice<LayoutPreset>(
                value: preset,
                options: [
                  for (final value in kLayoutPresets)
                    SettingsSegmentedOption<LayoutPreset>(
                      value: value,
                      label: _presetLabel(l10n, value),
                    ),
                ],
                width: 300,
                onChanged: (value) =>
                    onChanged(applyLayoutPreset(draft, value)),
              ),
            ),
          ],
        ),
        SettingsPanel(
          entries: settingsPanelEntries('layout.decks'),
          children: [
            SettingsRow(
              entry: settingsEntry(SettingsIds.layoutDecks),
              control: SettingsSegmentedChoice<int>(
                value: draft.numDecks,
                options: [
                  SettingsSegmentedOption<int>(
                    value: 2,
                    label: l10n.settingsLayoutDeckCountTwo,
                  ),
                  SettingsSegmentedOption<int>(
                    value: 4,
                    label: l10n.settingsLayoutDeckCountFour,
                  ),
                ],
                width: 160,
                onChanged: (count) => onChanged(
                  normalizeAppSettings(copyAppSettings(draft, numDecks: count)),
                ),
              ),
            ),
          ],
        ),
        SettingsCollapsiblePanel(
          entries: settingsPanelEntries('layout.waveforms'),
          topic: SettingsRow(
            entry: settingsEntry(SettingsIds.layoutWaveforms),
            control: SettingsHeaderSwitch(
              value: draft.showWaveform,
              semanticsLabel: l10n.settingsLayoutShowWaveform,
              onChanged: (show) =>
                  onChanged(copyAppSettings(draft, showWaveform: show)),
            ),
          ),
          options: draft.showWaveform
              ? [
                  SettingsRow(
                    entry: settingsEntry(SettingsIds.layoutWaveformPosition),
                    isTopic: false,
                    control: SettingsSegmentedChoice<WaveformPositionSetting>(
                      value: draft.waveformPosition,
                      options: [
                        for (final value in WaveformPositionSetting.values)
                          SettingsSegmentedOption<WaveformPositionSetting>(
                            value: value,
                            label: _positionLabel(l10n, value),
                            leading: _WaveformPositionGlyph(position: value),
                            iconOnly: true,
                          ),
                      ],
                      width: 300,
                      onChanged: (position) => onChanged(
                        copyAppSettings(draft, waveformPosition: position),
                      ),
                    ),
                  ),
                ]
              : null,
        ),
        SettingsCollapsiblePanel(
          entries: settingsPanelEntries('layout.mixer'),
          topic: SettingsRow(
            entry: settingsEntry(SettingsIds.layoutMixer),
            control: SettingsHeaderSwitch(
              value: draft.showMixer,
              semanticsLabel: l10n.settingsLayoutMixerEnable,
              onChanged: (value) =>
                  onChanged(copyAppSettings(draft, showMixer: value)),
            ),
          ),
          options: hasCrossfader
              ? [
                  SettingsRow(
                    entry: settingsEntry(SettingsIds.layoutCrossfader),
                    isTopic: false,
                    control: SettingsHeaderSwitch(
                      value: draft.showCrossfader,
                      semanticsLabel: l10n.settingsLayoutShowCrossfader,
                      onChanged: (value) => onChanged(
                        copyAppSettings(draft, showCrossfader: value),
                      ),
                    ),
                  ),
                ]
              : null,
        ),
        SettingsPanel(
          entries: settingsPanelEntries('layout.beatFx'),
          children: [
            SettingsRow(
              entry: settingsEntry(SettingsIds.layoutBeatFx),
              control: SettingsHeaderSwitch(
                value: draft.showFxBar,
                semanticsLabel: l10n.settingsLayoutFxBarEnable,
                onChanged: (value) =>
                    onChanged(copyAppSettings(draft, showFxBar: value)),
              ),
            ),
          ],
        ),
        SettingsCollapsiblePanel(
          entries: settingsPanelEntries('layout.library'),
          topic: SettingsRow(
            entry: settingsEntry(SettingsIds.layoutLibrary),
            control: SettingsSegmentedChoice<bool>(
              value: draft.libraryDrawerEnabled,
              options: [
                SettingsSegmentedOption<bool>(
                  value: false,
                  label: l10n.settingsLayoutLibraryDocked,
                ),
                SettingsSegmentedOption<bool>(
                  value: true,
                  label: l10n.settingsLayoutLibraryInDrawer,
                ),
              ],
              width: 240,
              onChanged: (value) => onChanged(
                copyAppSettings(draft, libraryDrawerEnabled: value),
              ),
            ),
          ),
          options: draft.libraryDrawerEnabled
              ? [
                  SettingsRow(
                    entry: settingsEntry(SettingsIds.layoutDrawerPosition),
                    isTopic: false,
                    control: SettingsSegmentedChoice<LibraryDrawerSideSetting>(
                      value: draft.libraryDrawerSide,
                      options: [
                        for (final value in LibraryDrawerSideSetting.values)
                          SettingsSegmentedOption<LibraryDrawerSideSetting>(
                            value: value,
                            label: _drawerSideLabel(l10n, value),
                          ),
                      ],
                      width: 300,
                      onChanged: (side) => onChanged(
                        copyAppSettings(draft, libraryDrawerSide: side),
                      ),
                    ),
                  ),
                ]
              : null,
        ),
        SettingsPanel(
          entries: settingsPanelEntries('layout.menuStyle'),
          children: [
            SettingsRow(
              entry: settingsEntry(SettingsIds.layoutMenuStyle),
              control: SettingsSelect<SelectStyleSetting>(
                dialogTitle: l10n.settingsUiSelectStyle,
                value: draft.selectStyle,
                options: const [
                  SelectStyleSetting.auto,
                  SelectStyleSetting.desktop,
                  SelectStyleSetting.mobile,
                ],
                labelBuilder: (mode) => selectStyleSettingLabel(l10n, mode),
                subtitleBuilder: (mode) =>
                    selectStyleSettingSubtitle(l10n, mode),
                onChanged: (mode) =>
                    onChanged(copyAppSettings(draft, selectStyle: mode)),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// Miniature of the deck row with the waveform band in its chosen slot.
class _WaveformPositionPreview extends StatelessWidget {
  const new({required this.position});

  final WaveformPositionSetting position;

  @override
  Widget build(BuildContext context) {
    final colors = context.theme.colors;
    final block = colors.mutedForeground.withValues(alpha: 0.35);
    final accent = colors.primary;
    final soft = colors.primary.withValues(alpha: 0.38);

    Widget sized(int flex, Color color) => Expanded(
      flex: flex,
      child: SettingsPreviewBlock(color: color),
    );
    Widget band(double height, Color color) => SizedBox(
      height: height,
      child: SettingsPreviewBlock(color: color),
    );
    Widget deckRow() => Expanded(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 2,
        children: [sized(3, block), sized(2, soft), sized(3, block)],
      ),
    );
    Widget stackedLanes() => Expanded(
      flex: 4,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 2,
        children: [
          Expanded(child: SettingsPreviewBlock(color: accent)),
          Expanded(child: SettingsPreviewBlock(color: accent)),
        ],
      ),
    );
    Widget sideBySideLanes() => Expanded(
      flex: 4,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 2,
        children: [
          Expanded(child: SettingsPreviewBlock(color: accent)),
          Expanded(child: SettingsPreviewBlock(color: accent)),
        ],
      ),
    );

    return switch (position) {
      WaveformPositionSetting.top => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 2,
        children: [band(6, accent), deckRow()],
      ),
      WaveformPositionSetting.bottom => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 2,
        children: [deckRow(), band(6, accent)],
      ),
      WaveformPositionSetting.middleHorizontal => Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 2,
        children: [sized(3, block), stackedLanes(), sized(3, block)],
      ),
      WaveformPositionSetting.middleVertical => Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 2,
        children: [sized(3, block), sideBySideLanes(), sized(3, block)],
      ),
    };
  }
}

/// The same miniature at segment scale, small enough to sit beside a label in
/// the segmented control while keeping the layout readable.
class _WaveformPositionGlyph extends StatelessWidget {
  const new({required this.position});

  final WaveformPositionSetting position;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 36,
      height: 20,
      child: _WaveformPositionPreview(position: position),
    );
  }
}
