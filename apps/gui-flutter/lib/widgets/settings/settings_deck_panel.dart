import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gui_flutter/core/models/settings_section.dart';
import 'package:gui_flutter/core/utils/settings_defaults.dart';
import 'package:gui_flutter/core/utils/tempo_format.dart';
import 'package:gui_flutter/l10n/app_localizations.dart';
import 'package:gui_flutter/providers/settings/settings_providers.dart';
import 'package:gui_flutter/src/rust/api/library.dart';
import 'package:gui_flutter/src/rust/api/settings.dart';
import 'package:gui_flutter/widgets/settings/settings_header_switch.dart';
import 'package:gui_flutter/widgets/settings/settings_numeric_stepper.dart';
import 'package:gui_flutter/widgets/settings/settings_panel.dart';
import 'package:gui_flutter/widgets/settings/settings_section_body.dart';
import 'package:gui_flutter/widgets/settings/settings_select.dart';
import 'package:gui_flutter/widgets/settings/settings_slider.dart';

class SettingsDeckPanel extends ConsumerWidget {
  const new({required this.draft, required this.onChanged, super.key});

  final AppSettings draft;
  final ValueChanged<AppSettings> onChanged;

  static const List<JogModeSetting> _jogModes = JogModeSetting.values;
  static const List<FaderStartOnNonZeroSetting> _faderStartOnNonZeroOptions =
      FaderStartOnNonZeroSetting.values;
  static const List<FaderStartOnZeroSetting> _faderStartOnZeroOptions =
      FaderStartOnZeroSetting.values;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final banks = ref.watch(samplerBanksProvider).value ?? const [];
    final l10n = AppLocalizations.of(context)!;

    return SettingsSectionBody(
      cards: [
        SettingsPanel(
          entries: settingsPanelEntries('deck.jog'),
          children: [
            SettingsRow(entry: settingsEntry(SettingsIds.deckJog)),
            SettingsRow(
              entry: settingsEntry(SettingsIds.deckTopJog),
              isTopic: false,
              control: SettingsSelect(
                dialogTitle: l10n.settingsDeckTopJogMode,
                value: draft.defaultTopJogMode,
                options: _jogModes,
                labelBuilder: (m) => _jogLabel(l10n, m),
                onChanged: (m) =>
                    onChanged(copyAppSettings(draft, defaultTopJogMode: m)),
              ),
            ),
            SettingsRow(
              entry: settingsEntry(SettingsIds.deckOuterJog),
              isTopic: false,
              control: SettingsSelect(
                dialogTitle: l10n.settingsDeckOuterJogMode,
                value: draft.defaultOuterJogMode,
                options: _jogModes,
                labelBuilder: (m) => _jogLabel(l10n, m),
                onChanged: (m) =>
                    onChanged(copyAppSettings(draft, defaultOuterJogMode: m)),
              ),
            ),
          ],
        ),
        SettingsPanel(
          entries: settingsPanelEntries('deck.autoCue'),
          children: [
            SettingsRow(
              entry: settingsEntry(SettingsIds.deckAutoCue),
              control: SettingsHeaderSwitch(
                value: draft.autoCue,
                semanticsLabel: l10n.settingsDeckAutoCueToggle,
                onChanged: (v) => onChanged(copyAppSettings(draft, autoCue: v)),
              ),
            ),
          ],
        ),
        SettingsCollapsiblePanel(
          entries: settingsPanelEntries('deck.endWarning'),
          topic: SettingsRow(
            entry: settingsEntry(SettingsIds.deckEndWarning),
            control: SettingsHeaderSwitch(
              value: draft.trackEndWarning,
              semanticsLabel: l10n.settingsDeckEndWarningToggle,
              onChanged: (v) =>
                  onChanged(copyAppSettings(draft, trackEndWarning: v)),
            ),
          ),
          options: draft.trackEndWarning
              ? [
                  SettingsRow(
                    entry: settingsEntry(SettingsIds.deckEndWarningWindow),
                    isTopic: false,
                    control: _EndWarningSlider(
                      value: draft.trackEndWarningSecs,
                      onChanged: (seconds) => onChanged(
                        copyAppSettings(draft, trackEndWarningSecs: seconds),
                      ),
                    ),
                  ),
                ]
              : null,
        ),
        SettingsCollapsiblePanel(
          entries: settingsPanelEntries('deck.vinylBrake'),
          topic: SettingsRow(
            entry: settingsEntry(SettingsIds.deckVinylBrake),
            control: SettingsHeaderSwitch(
              value: draft.vinylBrakePause,
              semanticsLabel: l10n.settingsDeckVinylBrakePauseToggle,
              onChanged: (v) =>
                  onChanged(copyAppSettings(draft, vinylBrakePause: v)),
            ),
          ),
          options: draft.vinylBrakePause
              ? [
                  SettingsRow(
                    entry: settingsEntry(SettingsIds.deckVinylBrakeStopTime),
                    isTopic: false,
                    control: SettingsNumericStepper(
                      value: draft.vinylBrakeStopSecs,
                      min: kMinVinylBrakeStopSecs,
                      max: kMaxVinylBrakeStopSecs,
                      step: kVinylBrakeStopSecsStep,
                      format: (v) => '${v.toStringAsFixed(2)} s',
                      fieldLabel: l10n.settingsDeckVinylBrakeStopTime,
                      onChanged: (v) => onChanged(
                        copyAppSettings(draft, vinylBrakeStopSecs: v),
                      ),
                    ),
                  ),
                ]
              : null,
        ),
        SettingsCollapsiblePanel(
          entries: settingsPanelEntries('deck.faderStart'),
          topic: SettingsRow(
            entry: settingsEntry(SettingsIds.deckFaderStart),
            control: SettingsHeaderSwitch(
              value: draft.faderStartEnabled,
              semanticsLabel: l10n.settingsDeckFaderStartToggle,
              onChanged: (v) =>
                  onChanged(copyAppSettings(draft, faderStartEnabled: v)),
            ),
          ),
          options: draft.faderStartEnabled
              ? [
                  SettingsRow(
                    entry: settingsEntry(SettingsIds.deckFaderStartThreshold),
                    isTopic: false,
                    control: SettingsNumericStepper(
                      value: draft.faderStartThresholdPct.toDouble(),
                      min: 1,
                      max: 20,
                      step: 1,
                      format: (v) => l10n
                          .settingsDeckFaderStartThresholdPercent(v.round()),
                      fieldLabel: l10n.settingsDeckFaderStartThreshold,
                      onChanged: (v) => onChanged(
                        copyAppSettings(
                          draft,
                          faderStartThresholdPct: v.round(),
                        ),
                      ),
                    ),
                  ),
                  SettingsRow(
                    entry: settingsEntry(SettingsIds.deckFaderStartOpen),
                    isTopic: false,
                    control: SettingsSelect(
                      dialogTitle: l10n.settingsDeckFaderStartOnNonZero,
                      value: draft.faderStartOnNonZero,
                      options: _faderStartOnNonZeroOptions,
                      labelBuilder: (m) => _faderStartOnNonZeroLabel(l10n, m),
                      onChanged: (m) => onChanged(
                        copyAppSettings(draft, faderStartOnNonZero: m),
                      ),
                    ),
                  ),
                  SettingsRow(
                    entry: settingsEntry(SettingsIds.deckFaderStartClose),
                    isTopic: false,
                    control: SettingsSelect(
                      dialogTitle: l10n.settingsDeckFaderStartOnZero,
                      value: draft.faderStartOnZero,
                      options: _faderStartOnZeroOptions,
                      labelBuilder: (m) => _faderStartOnZeroLabel(l10n, m),
                      onChanged: (m) => onChanged(
                        copyAppSettings(draft, faderStartOnZero: m),
                      ),
                    ),
                  ),
                ]
              : null,
        ),
        SettingsPanel(
          entries: settingsPanelEntries('deck.tempoKey'),
          children: [
            SettingsRow(entry: settingsEntry(SettingsIds.deckTempoKey)),
            SettingsRow(
              entry: settingsEntry(SettingsIds.deckTempoRange),
              isTopic: false,
              control: SettingsSelect(
                dialogTitle: l10n.settingsDeckDefaultTempoRange,
                value: draft.defaultTempoRange,
                options: _tempoRangeOptions(draft),
                labelBuilder: formatTempoRange,
                onChanged: (step) =>
                    onChanged(copyAppSettings(draft, defaultTempoRange: step)),
              ),
            ),
            SettingsRow(
              entry: settingsEntry(SettingsIds.deckKeyLock),
              isTopic: false,
              control: SettingsHeaderSwitch(
                value: draft.defaultKeyLock,
                onChanged: (v) =>
                    onChanged(copyAppSettings(draft, defaultKeyLock: v)),
              ),
            ),
          ],
        ),
        SettingsPanel(
          entries: settingsPanelEntries('deck.sampler'),
          children: [
            SettingsRow(entry: settingsEntry(SettingsIds.deckSampler)),
            SettingsRow(
              entry: settingsEntry(SettingsIds.deckSamplerPlayMode),
              isTopic: false,
              control: SettingsSelect(
                dialogTitle: l10n.settingsDeckSamplerPlayMode,
                value: draft.samplerPlayMode,
                options: SamplerPlayModeSetting.values,
                labelBuilder: (m) => switch (m) {
                  SamplerPlayModeSetting.oneshot =>
                    l10n.settingsDeckSamplerPlayOneshot,
                  SamplerPlayModeSetting.hold =>
                    l10n.settingsDeckSamplerPlayHold,
                  SamplerPlayModeSetting.loop =>
                    l10n.settingsDeckSamplerPlayLoop,
                },
                onChanged: (m) =>
                    onChanged(copyAppSettings(draft, samplerPlayMode: m)),
              ),
            ),
            for (var deck = 0; deck < draft.numDecks; deck++)
              SettingsRow(
                entry: settingsEntry(_deckBankEntryId(deck)),
                isTopic: false,
                control: SettingsSelect<String?>(
                  dialogTitle: _deckBankLabel(l10n, deck),
                  value: draft.deckDefaultSamplerBankId[deck],
                  options: _bankOptions(
                    banks,
                    draft.deckDefaultSamplerBankId[deck],
                  ),
                  labelBuilder: (id) => _bankLabel(l10n, banks, id),
                  onChanged: (bankId) => _setDeckBank(deck, bankId),
                ),
              ),
          ],
        ),
      ],
    );
  }

  static String _deckBankEntryId(int deck) => switch (deck) {
    0 => SettingsIds.deckSamplerBankA,
    1 => SettingsIds.deckSamplerBankB,
    2 => SettingsIds.deckSamplerBankC,
    _ => SettingsIds.deckSamplerBankD,
  };

  static String _deckBankLabel(AppLocalizations l10n, int deck) =>
      switch (deck) {
        0 => l10n.settingsDeckDefaultSamplerBankA,
        1 => l10n.settingsDeckDefaultSamplerBankB,
        2 => l10n.settingsDeckDefaultSamplerBankC,
        _ => l10n.settingsDeckDefaultSamplerBankD,
      };

  void _setDeckBank(int deck, String? bankId) {
    final banks = List<String?>.from(draft.deckDefaultSamplerBankId);
    while (banks.length < draft.numDecks) {
      banks.add(null);
    }
    banks[deck] = bankId;
    onChanged(copyAppSettings(draft, deckDefaultSamplerBankId: banks));
  }

  static List<double> _tempoRangeOptions(AppSettings draft) {
    const eps = 1e-4;
    final steps = [
      for (final step in draft.tempoRangeSteps)
        if (step.isFinite && step > 0) step,
    ];
    final options = steps.isEmpty ? List<double>.from(kTempoRangeSteps) : steps;
    if (!options.any((s) => (s - draft.defaultTempoRange).abs() < eps)) {
      options.insert(0, draft.defaultTempoRange);
    }
    return options;
  }

  static List<String?> _bankOptions(
    List<SamplerBankInfo> banks,
    String? selected,
  ) {
    return [
      null,
      if (selected != null && !banks.any((b) => b.id == selected)) selected,
      for (final bank in banks) bank.id,
    ];
  }

  static String _bankLabel(
    AppLocalizations l10n,
    List<SamplerBankInfo> banks,
    String? id,
  ) {
    if (id == null) {
      return l10n.commonNone;
    }
    for (final bank in banks) {
      if (bank.id == id) {
        return bank.name;
      }
    }
    return id;
  }

  static String _jogLabel(AppLocalizations l10n, JogModeSetting mode) =>
      switch (mode) {
        JogModeSetting.vinyl => l10n.settingsDeckJogVinyl,
        JogModeSetting.pitchBend => l10n.settingsDeckJogPitchBend,
        JogModeSetting.ignore => l10n.settingsDeckJogIgnore,
      };

  static String _faderStartOnNonZeroLabel(
    AppLocalizations l10n,
    FaderStartOnNonZeroSetting value,
  ) => switch (value) {
    FaderStartOnNonZeroSetting.play => l10n.settingsDeckFaderStartOnNonZeroPlay,
    FaderStartOnNonZeroSetting.togglePlay =>
      l10n.settingsDeckFaderStartOnNonZeroTogglePlay,
    FaderStartOnNonZeroSetting.nothing =>
      l10n.settingsDeckFaderStartOnNonZeroNothing,
  };

  static String _faderStartOnZeroLabel(
    AppLocalizations l10n,
    FaderStartOnZeroSetting value,
  ) => switch (value) {
    FaderStartOnZeroSetting.pause => l10n.settingsDeckFaderStartOnZeroPause,
    FaderStartOnZeroSetting.pauseAndCue =>
      l10n.settingsDeckFaderStartOnZeroPauseAndCue,
    FaderStartOnZeroSetting.nothing => l10n.settingsDeckFaderStartOnZeroNothing,
  };
}

/// Warning window in seconds, snapped to the slider's 5 s grid. The row's
/// switch, not the value, decides whether the blink happens.
class _EndWarningSlider extends StatelessWidget with SettingsRowControl {
  const new({required this.value, required this.onChanged});

  final int value;
  final ValueChanged<int> onChanged;

  static int _snap(double seconds) =>
      ((seconds / kTrackEndWarningSecsStep).round() * kTrackEndWarningSecsStep)
          .clamp(kMinTrackEndWarningSecs, kMaxTrackEndWarningSecs);

  static AppLocalizations _l10nOf(BuildContext context) =>
      AppLocalizations.of(context)!;

  @override
  double preferredWidthFor(BuildContext context) =>
      _buildSlider(_l10nOf(context)).preferredWidthFor(context);

  SettingsSlider _buildSlider(AppLocalizations l10n) {
    final seconds = value.clamp(
      kMinTrackEndWarningSecs,
      kMaxTrackEndWarningSecs,
    );
    return SettingsSlider(
      value: seconds.toDouble(),
      defaultValue: kDefaultTrackEndWarningSecs.toDouble(),
      min: kMinTrackEndWarningSecs.toDouble(),
      max: kMaxTrackEndWarningSecs.toDouble(),
      divisions:
          (kMaxTrackEndWarningSecs - kMinTrackEndWarningSecs) ~/
          kTrackEndWarningSecsStep,
      readout: l10n.settingsDeckEndWarningSecondsLabel(
        seconds.toString().padLeft(2, '0'),
      ),
      semanticFormatterCallback: (v) =>
          l10n.settingsDeckEndWarningSeconds(_snap(v)),
      onChanged: (v) => onChanged(_snap(v)),
    );
  }

  @override
  Widget build(BuildContext context) => _buildSlider(_l10nOf(context));
}
