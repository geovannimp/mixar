import 'package:flutter/widgets.dart';
import 'package:gui_flutter/core/models/settings_section.dart';
import 'package:gui_flutter/core/utils/settings_defaults.dart';
import 'package:gui_flutter/l10n/app_localizations.dart';
import 'package:gui_flutter/src/rust/api/settings.dart';
import 'package:gui_flutter/widgets/settings/settings_header_switch.dart';
import 'package:gui_flutter/widgets/settings/settings_panel.dart';
import 'package:gui_flutter/widgets/settings/settings_section_body.dart';
import 'package:gui_flutter/widgets/settings/settings_slider.dart';
import 'package:gui_flutter/widgets/shell/mixar_input.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';

class SettingsSessionPanel extends StatelessWidget {
  const new({required this.draft, required this.onChanged, super.key});

  final AppSettings draft;
  final ValueChanged<AppSettings> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return SettingsSectionBody(
      cards: [
        SettingsCollapsiblePanel(
          entries: settingsPanelEntries(SettingsPanelIds.sessionHistory),
          topic: SettingsRow(
            entry: settingsEntry(SettingsIds.sessionHistory),
            control: SettingsHeaderSwitch(
              value: draft.historyEnabled,
              semanticsLabel: l10n.settingsSessionRecordHistory,
              onChanged: (enabled) =>
                  onChanged(copyAppSettings(draft, historyEnabled: enabled)),
            ),
          ),
          options: [
            SettingsRow(
              entry: settingsEntry(SettingsIds.sessionIdleTimeout),
              isTopic: false,
              control: _InputControl(
                initialValue: '${draft.historySessionIdleMinutes}',
                suffix: l10n.settingsSessionMinutes,
                onChanged: (text) {
                  final parsed = int.tryParse(text.trim());
                  if (parsed != null && parsed > 0) {
                    onChanged(
                      copyAppSettings(draft, historySessionIdleMinutes: parsed),
                    );
                  }
                },
              ),
            ),
            SettingsRow(
              entry: settingsEntry(SettingsIds.sessionMinPlay),
              isTopic: false,
              control: _InputControl(
                initialValue: '${draft.historyMinPlaySeconds}',
                suffix: l10n.settingsSessionSeconds,
                onChanged: (text) {
                  final parsed = int.tryParse(text.trim());
                  if (parsed != null && parsed > 0) {
                    onChanged(
                      copyAppSettings(draft, historyMinPlaySeconds: parsed),
                    );
                  }
                },
              ),
            ),
            SettingsRow(
              entry: settingsEntry(SettingsIds.sessionMinDeckVolume),
              isTopic: false,
              control: _MinDeckVolumeSlider(
                value: draft.historyMinDeckVolume,
                onChanged: (volume) => onChanged(
                  copyAppSettings(draft, historyMinDeckVolume: volume),
                ),
              ),
            ),
          ],
          expanded: draft.historyEnabled,
        ),
      ],
    );
  }
}

class _InputControl extends StatefulWidget with SettingsRowControl {
  const new({
    required this.initialValue,
    required this.suffix,
    required this.onChanged,
  });

  final String initialValue;
  final String suffix;
  final ValueChanged<String> onChanged;

  @override
  double get preferredWidth => 180;

  @override
  State<_InputControl> createState() => _InputControlState();
}

class _InputControlState extends State<_InputControl> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialValue,
  );

  @override
  void didUpdateWidget(_InputControl oldWidget) {
    super.didUpdateWidget(oldWidget);
    final next = widget.initialValue;
    if (next == _controller.text) {
      return;
    }
    final selection = _controller.selection;
    final offset = selection.isValid
        ? selection.baseOffset.clamp(0, next.length).toInt()
        : next.length;
    _controller.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: offset),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return SizedBox(
      width: 180,
      height: settingsControlHeight(),
      child: Center(
        child: MixarInput(
          controller: _controller,
          trailing: Padding(
            padding: const EdgeInsets.only(right: 12),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 72),
              child: Text(
                widget.suffix,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.typography.body.sm.copyWith(
                  color: theme.colors.mutedForeground,
                ),
              ),
            ),
          ),
          onChanged: widget.onChanged,
        ),
      ),
    );
  }
}

class _MinDeckVolumeSlider extends StatelessWidget with SettingsRowControl {
  const new({required this.value, required this.onChanged});

  final double value;
  final ValueChanged<double> onChanged;

  static double _snap(double volume) {
    return (volume.clamp(0.0, 1.0) * 100).round() / 100.0;
  }

  SettingsSlider _buildSlider(AppLocalizations l10n) {
    final snapped = _snap(value);
    final label = '${(snapped * 100).toStringAsFixed(0)}%';
    return SettingsSlider(
      value: snapped,
      defaultValue: kDefaultHistoryMinDeckVolume,
      divisions: 100,
      readout: label,
      onChanged: (v) => onChanged(_snap(v)),
      semanticFormatterCallback: (v) =>
          l10n.settingsSessionPercentSemantics((v * 100).round()),
    );
  }

  @override
  double preferredWidthFor(BuildContext context) =>
      _buildSlider(AppLocalizations.of(context)!).preferredWidthFor(context);

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return _buildSlider(l10n);
  }
}
