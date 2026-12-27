import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gui_flutter/core/models/settings_section.dart';
import 'package:gui_flutter/core/theme/mixar_button_style.dart';
import 'package:gui_flutter/core/utils/settings_defaults.dart';
import 'package:gui_flutter/l10n/app_localizations.dart';
import 'package:gui_flutter/providers/shell/controller_providers.dart';
import 'package:gui_flutter/src/rust/api/controller.dart';
import 'package:gui_flutter/src/rust/api/settings.dart';
import 'package:gui_flutter/widgets/settings/controller_mapping_row.dart';
import 'package:gui_flutter/widgets/settings/settings_panel.dart';
import 'package:gui_flutter/widgets/settings/settings_search_scope.dart';
import 'package:gui_flutter/widgets/settings/settings_section_body.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:gui_flutter/widgets/shell/mixar_toast.dart';

class SettingsControllersPanel extends ConsumerStatefulWidget {
  const new({required this.draft, required this.onChanged, super.key});

  final AppSettings draft;
  final ValueChanged<AppSettings> onChanged;

  @override
  ConsumerState<SettingsControllersPanel> createState() =>
      _SettingsControllersPanelState();
}

class _SettingsControllersPanelState
    extends ConsumerState<SettingsControllersPanel> {
  var _busy = false;

  Future<void> _run(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
    } catch (e) {
      if (mounted) {
        showMixarToast(
          context: context,
          variant: MixarToastVariant.destructive,
          title: Text('$e'),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  void _setTrusted(String deviceId, bool trusted) {
    final next = List<String>.from(widget.draft.trustedControllerDeviceIds);
    if (trusted) {
      if (!next.contains(deviceId)) {
        next.add(deviceId);
      }
    } else {
      next.remove(deviceId);
    }
    widget.onChanged(
      copyAppSettings(widget.draft, trustedControllerDeviceIds: next),
    );
  }

  void _setAlwaysSwitchAudio(String deviceId, bool alwaysSwitch) {
    final next = List<String>.from(widget.draft.alwaysSwitchAudioDeviceIds);
    if (alwaysSwitch) {
      if (!next.contains(deviceId)) {
        next.add(deviceId);
      }
    } else {
      next.remove(deviceId);
    }
    widget.onChanged(
      copyAppSettings(widget.draft, alwaysSwitchAudioDeviceIds: next),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final l10n = AppLocalizations.of(context)!;
    // Runtime controller instances are not catalog rows: search results show
    // and count only the catalog topic rows; opening the section shows the
    // live mappings and ports.
    final searchingResults = SettingsSearchScope.filterOf(context) != null;
    final mappings = ref.watch(controllerMappingsProvider);
    final devices = ref.watch(controllerDevicesProvider);
    final attachedIds = ref.watch(attachedMappingIdsProvider);
    final transport = ref.watch(controllerTransportProvider).value;
    final mappingList =
        mappings.asData?.value ?? const <ControllerMappingInfo>[];

    final mappingChildren = <Widget>[
      SettingsRow(
        entry: settingsEntry(SettingsIds.controllersMappings),
        control: SettingsButtonControl(
          label: l10n.settingsControllersUpdateAll,
          variant: MixarButtonVariant.outline,
          size: settingsButtonSize(),
          onPress: transport == null || _busy
              ? null
              : () => _run(() async {
                  await transport.updateAllMappings();
                  if (mounted) {
                    ref.invalidate(controllerMappingsProvider);
                  }
                }),
        ),
      ),
      if (!searchingResults)
        ...mappings.when(
          data: (rows) {
            if (rows.isEmpty) {
              return [
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: kSettingsRowSideInset,
                    vertical: 14,
                  ),
                  child: Text(
                    l10n.settingsControllersNoMappings,
                    style: theme.typography.body.sm.copyWith(
                      color: theme.colors.mutedForeground,
                    ),
                  ),
                ),
              ];
            }
            return [
              for (final row in rows)
                ControllerMappingRow(
                  mapping: row,
                  attached: attachedIds.contains(row.id),
                  trusted: widget.draft.trustedControllerDeviceIds.contains(
                    row.deviceId,
                  ),
                  alwaysSwitchAudio: widget.draft.alwaysSwitchAudioDeviceIds
                      .contains(row.deviceId),
                  attachBusy: _busy || transport == null,
                  trustBusy: _busy,
                  audioBusy: _busy,
                  onToggleAttach: (enabled) => _run(
                    () => enabled
                        ? transport!.enableMapping(mappingId: row.id)
                        : transport!.disableMapping(mappingId: row.id),
                  ),
                  onToggleTrust: (trusted) =>
                      _setTrusted(row.deviceId, trusted),
                  onToggleAudio: (alwaysSwitch) =>
                      _setAlwaysSwitchAudio(row.deviceId, alwaysSwitch),
                  onUpdate: () => _run(() async {
                    await transport!.updateMapping(mappingId: row.id);
                    if (mounted) {
                      ref.invalidate(controllerMappingsProvider);
                    }
                  }),
                ),
            ];
          },
          loading: () => [
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: kSettingsRowSideInset,
                vertical: 14,
              ),
              child: Text(
                l10n.commonLoading,
                style: theme.typography.body.sm.copyWith(
                  color: theme.colors.mutedForeground,
                ),
              ),
            ),
          ],
          error: (e, _) => [
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: kSettingsRowSideInset,
                vertical: 14,
              ),
              child: Text(
                '$e',
                style: theme.typography.body.sm.copyWith(
                  color: theme.colors.destructive,
                ),
              ),
            ),
          ],
        ),
    ];

    final portChildren = <Widget>[
      SettingsRow(entry: settingsEntry(SettingsIds.controllersMidiPorts)),
      if (!searchingResults)
        ...devices.when(
          data: (rows) {
            if (rows.isEmpty) {
              return [
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: kSettingsRowSideInset,
                    vertical: 14,
                  ),
                  child: Text(
                    l10n.settingsControllersNoMidiPorts,
                    style: theme.typography.body.sm.copyWith(
                      color: theme.colors.mutedForeground,
                    ),
                  ),
                ),
              ];
            }
            return [
              for (final device in rows)
                _MidiPortRow(device: device, mappings: mappingList),
            ];
          },
          loading: () => [
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: kSettingsRowSideInset,
                vertical: 14,
              ),
              child: Text(
                l10n.commonLoading,
                style: theme.typography.body.sm.copyWith(
                  color: theme.colors.mutedForeground,
                ),
              ),
            ),
          ],
          error: (e, _) => [
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: kSettingsRowSideInset,
                vertical: 14,
              ),
              child: Text(
                '$e',
                style: theme.typography.body.sm.copyWith(
                  color: theme.colors.destructive,
                ),
              ),
            ),
          ],
        ),
    ];

    return SettingsSectionBody(
      cards: [
        SettingsPanel(
          entries: settingsPanelEntries(SettingsPanelIds.controllersMappings),
          children: mappingChildren,
        ),
        SettingsPanel(
          entries: settingsPanelEntries(SettingsPanelIds.controllersMidiPorts),
          children: portChildren,
        ),
      ],
    );
  }
}

/// One detected MIDI port: direction chip, port name, and mapping match.
class _MidiPortRow extends StatelessWidget {
  const new({required this.device, required this.mappings});

  final ControllerDeviceInfo device;
  final List<ControllerMappingInfo> mappings;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final l10n = AppLocalizations.of(context)!;
    final mappingId = device.matchedMappingId;
    String label;
    if (mappingId == null) {
      label = l10n.settingsControllersNoMapping;
    } else {
      final mappedName = mappings
          .where((m) => m.id == mappingId)
          .map(
            (m) => [
              m.vendorName,
              m.productName,
            ].where((part) => part.isNotEmpty).join(' '),
          )
          .firstWhere((name) => name.isNotEmpty, orElse: () => mappingId);
      label = mappedName;
    }
    final style = theme.typography.body.sm.copyWith(
      fontSize: 14,
      fontWeight: FontWeight.w500,
      color: mappingId == null
          ? theme.colors.mutedForeground
          : theme.colors.primary,
      height: 1.25,
    );
    return SettingsRow.raw(
      titleOverride: device.portName,
      isTopic: false,
      leading: _DirectionBadge(direction: device.direction),
      control: SettingsTextControl(text: label, style: style, maxWidth: 300),
    );
  }
}

/// Input/output chip for a MIDI port row (teal input, muted output).
class _DirectionBadge extends StatelessWidget {
  const new({required this.direction});

  final ControllerDeviceDirection direction;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final l10n = AppLocalizations.of(context)!;
    final input = direction == ControllerDeviceDirection.input;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.colors.secondary,
        border: Border.all(
          color: theme.colors.border,
          width: theme.style.borderWidth,
        ),
        borderRadius: theme.style.borderRadius.pill,
      ),
      child: SizedBox(
        width: 44,
        height: 24,
        child: Center(
          child: Text(
            input
                ? l10n.settingsControllersDirectionIn
                : l10n.settingsControllersDirectionOut,
            style: theme.typography.body.xs.copyWith(
              fontSize: 12,
              color: input
                  ? theme.colors.primary
                  : theme.colors.mutedForeground,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.4,
            ),
          ),
        ),
      ),
    );
  }
}
