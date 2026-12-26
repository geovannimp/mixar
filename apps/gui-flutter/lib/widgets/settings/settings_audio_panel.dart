import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gui_flutter/core/models/settings_section.dart';
import 'package:gui_flutter/core/utils/controller_audio.dart';
import 'package:gui_flutter/core/utils/settings_defaults.dart';
import 'package:gui_flutter/l10n/app_localizations.dart';
import 'package:gui_flutter/providers/settings/settings_providers.dart';
import 'package:gui_flutter/src/rust/api/engine.dart';
import 'package:gui_flutter/src/rust/api/settings.dart';
import 'package:gui_flutter/widgets/settings/settings_bus_route_fields.dart';
import 'package:gui_flutter/widgets/settings/settings_glow_flash.dart';
import 'package:gui_flutter/widgets/settings/settings_header_switch.dart';
import 'package:gui_flutter/widgets/settings/settings_panel.dart';
import 'package:gui_flutter/widgets/settings/settings_section_body.dart';
import 'package:gui_flutter/widgets/settings/settings_select.dart';
import 'package:gui_flutter/widgets/settings/settings_slider.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';

class SettingsAudioPanel extends ConsumerWidget {
  const new({
    required this.draft,
    required this.onChanged,
    required this.previewBusCardKey,
    this.highlightPreviewBus = false,
    super.key,
  });

  final AppSettings draft;
  final ValueChanged<AppSettings> onChanged;
  final GlobalKey previewBusCardKey;
  final bool highlightPreviewBus;

  static const _resamplerQualities = ['low', 'medium', 'high'];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final devicesAsync = ref.watch(audioDevicesProvider);
    final deviceList = devicesAsync.value ?? const <OutputDevice>[];
    final masterRoute = effectiveMasterBus(draft);
    final previewRoute = effectivePreviewBus(draft);
    final masterBadge = _controllerOverrideBadge(context, draft, master: true);
    final previewBadge = _controllerOverrideBadge(
      context,
      draft,
      master: false,
    );

    return SettingsSectionBody(
      cards: [
        SettingsPanel(
          entries: settingsPanelEntries('audio.engine'),
          children: [
            SettingsRow(
              entry: settingsEntry(SettingsIds.audioResampler),
              control: SettingsSelect(
                dialogTitle: l10n.settingsAudioResamplerQuality,
                value: draft.resamplerQuality,
                options: _resamplerQualities,
                labelBuilder: (v) => switch (v) {
                  'low' => l10n.settingsAudioResamplerLow,
                  'high' => l10n.settingsAudioResamplerHigh,
                  _ => l10n.settingsAudioResamplerMedium,
                },
                onChanged: (q) =>
                    onChanged(copyAppSettings(draft, resamplerQuality: q)),
              ),
            ),
            SettingsRow(
              entry: settingsEntry(SettingsIds.audioBufferSize),
              isTopic: false,
              control: _BufferSizeSlider(
                value: draft.bufferSize,
                onChanged: (v) =>
                    onChanged(copyAppSettings(draft, bufferSize: v)),
              ),
            ),
          ],
        ),
        SettingsPanel(
          entries: settingsPanelEntries('audio.master'),
          children: [
            SettingsRow(
              entry: settingsEntry(SettingsIds.audioMasterBus),
              control: masterBadge == null
                  ? null
                  : SettingsControlGroup(
                      preferredWidth: 250,
                      fillsWidth: false,
                      children: [
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 240),
                          child: masterBadge,
                        ),
                      ],
                    ),
            ),
            SettingsBusRouteFields(
              route: masterRoute,
              devices: deviceList,
              devicesLoading: devicesAsync.isLoading,
              // Only a live preview bus shares the master's stream.
              siblingBus: draft.previewEnabled ? previewRoute : null,
              onChanged: (bus) =>
                  onChanged(editControllerAudioBus(draft, bus, master: true)),
            ),
          ],
        ),
        SettingsGlowFlash(
          key: previewBusCardKey,
          active: highlightPreviewBus,
          child: SettingsCollapsiblePanel(
            entries: settingsPanelEntries('audio.preview'),
            topic: SettingsRow(
              entry: settingsEntry(SettingsIds.audioPreviewBus),
              control: SettingsControlGroup(
                staysTrailing: true,
                spacing: 12,
                children: [
                  if (previewBadge != null)
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 230),
                      child: previewBadge,
                    ),
                  SettingsHeaderSwitch(
                    value: draft.previewEnabled,
                    semanticsLabel: l10n.settingsAudioPreviewBus,
                    onChanged: (v) =>
                        onChanged(copyAppSettings(draft, previewEnabled: v)),
                  ),
                ],
              ),
            ),
            options: draft.previewEnabled
                ? [
                    SettingsBusRouteFields(
                      route: previewRoute,
                      devices: deviceList,
                      devicesLoading: devicesAsync.isLoading,
                      siblingBus: masterRoute,
                      deviceEntryId: SettingsIds.audioPreviewDevice,
                      sampleRateEntryId: SettingsIds.audioPreviewSampleRate,
                      channelModeEntryId: SettingsIds.audioPreviewChannelMode,
                      channelsEntryId: SettingsIds.audioPreviewChannels,
                      onChanged: (bus) => onChanged(
                        editControllerAudioBus(draft, bus, master: false),
                      ),
                    ),
                  ]
                : null,
          ),
        ),
      ],
    );
  }
}

/// Inline marker for a bus a controller mapping currently owns.
Widget? _controllerOverrideBadge(
  BuildContext context,
  AppSettings draft, {
  required bool master,
}) {
  final override = draft.controllerAudioOverride;
  if (override == null || !controllerAudioOverridesBus(draft, master: master)) {
    return null;
  }
  final l10n = AppLocalizations.of(context)!;
  return _ControllerOverrideBadge(
    text: l10n.settingsAudioControllerOverride(override.controllerLabel),
  );
}

class _ControllerOverrideBadge extends StatelessWidget {
  const new({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.colors.accentTint,
        border: Border.all(color: theme.colors.accent),
        borderRadius: theme.style.borderRadius.pill,
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        child: Text(
          text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.typography.body.xs.copyWith(
            color: theme.colors.accent,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

class _BufferSizeSlider extends StatelessWidget {
  const new({required this.value, required this.onChanged});

  static const _min = 64;
  static const _max = 2048;
  static const _step = 64;
  static const int _indexMax = (_max - _min) ~/ _step;

  final int value;
  final ValueChanged<int> onChanged;

  static int _snap(int frames) {
    final snapped = ((frames / _step).round()) * _step;
    return snapped.clamp(_min, _max);
  }

  static double _toNorm(int frames) {
    final index = ((frames - _min) / _step).round().clamp(0, _indexMax);
    return index / _indexMax;
  }

  static int _fromNorm(double norm) {
    final index = (norm * _indexMax).round().clamp(0, _indexMax);
    return _min + index * _step;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final snapped = _snap(value);

    return SettingsSlider(
      value: _toNorm(snapped),
      defaultValue: _toNorm(kDefaultBufferSize),
      divisions: _indexMax,
      readout: '$snapped',
      onChanged: (norm) => onChanged(_fromNorm(norm)),
      semanticFormatterCallback: (norm) =>
          l10n.settingsAudioBufferSizeSemantics(_fromNorm(norm)),
    );
  }
}
