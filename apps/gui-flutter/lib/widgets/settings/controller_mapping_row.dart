import 'package:flutter/widgets.dart';
import 'package:gui_flutter/l10n/app_localizations.dart';
import 'package:gui_flutter/src/rust/api/controller.dart';
import 'package:gui_flutter/widgets/settings/settings_joined_toggles.dart';
import 'package:gui_flutter/widgets/settings/settings_panel.dart';
import 'package:gui_flutter/widgets/shell/app_button.dart';
import 'package:gui_flutter/widgets/shell/mixar_menu_anchor.dart';
import 'package:gui_flutter/widgets/shell/mixar_menu_item.dart';
import 'package:gui_flutter/widgets/shell/mixar_menu_label.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// Below this width the toggles drop under the mapping name.
const _kStackBreakpoint = kSettingsRowWrapBreakpoint;

class ControllerMappingRow extends StatelessWidget {
  const new({
    required this.mapping,
    required this.attached,
    required this.trusted,
    required this.attachBusy,
    required this.trustBusy,
    required this.audioBusy,
    required this.alwaysSwitchAudio,
    required this.onToggleAttach,
    required this.onToggleTrust,
    required this.onToggleAudio,
    required this.onUpdate,
    super.key,
  });

  final ControllerMappingInfo mapping;
  final bool attached;
  final bool trusted;
  final bool alwaysSwitchAudio;
  final bool attachBusy;
  final bool trustBusy;
  final bool audioBusy;
  final ValueChanged<bool> onToggleAttach;
  final ValueChanged<bool> onToggleTrust;
  final ValueChanged<bool> onToggleAudio;
  final VoidCallback onUpdate;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final l10n = AppLocalizations.of(context)!;
    final name = [
      mapping.vendorName,
      mapping.productName,
    ].where((s) => s.isNotEmpty).join(' ');
    final version = mapping.version;
    final statusLabel = attached
        ? l10n.settingsControllersAttached
        : mapping.updateAvailable
        ? l10n.settingsControllersUpdateAvailable
        : null;
    final status = switch ((version, statusLabel)) {
      (final v?, final s?) => l10n.settingsControllersVersionStatus(v, s),
      (final v?, null) => l10n.settingsControllersVersion(v),
      (null, final s?) => s,
      (null, null) => '',
    };
    final audio = mapping.audio;
    final hasAudioRoutes =
        audio?.masterChannels != null || audio?.headphoneChannels != null;

    final leading = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      spacing: 2,
      children: [
        Text(
          name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.typography.body.sm.copyWith(
            fontSize: 14,
            fontWeight: FontWeight.w500,
            height: 1.25,
          ),
        ),
        if (status.isNotEmpty)
          Text(
            status,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.typography.body.xs.copyWith(
              color: theme.colors.mutedForeground,
              fontSize: 13,
              height: 1.25,
            ),
          ),
      ],
    );

    final toggles = SettingsJoinedToggles(
      options: [
        SettingsToggleOption(
          label: l10n.settingsControllersAttach,
          value: attached,
          enabled: !attachBusy,
          semanticsLabel: l10n.settingsControllersEnableSemantics(name),
          onChanged: onToggleAttach,
        ),
        SettingsToggleOption(
          label: l10n.settingsControllersTrust,
          value: trusted,
          enabled: !trustBusy,
          semanticsLabel: l10n.settingsControllersTrustSemantics(name),
          onChanged: onToggleTrust,
        ),
        if (hasAudioRoutes)
          SettingsToggleOption(
            label: l10n.settingsControllersAudio,
            value: alwaysSwitchAudio,
            enabled: !audioBusy,
            semanticsLabel: l10n.settingsControllersAudioSemantics(name),
            onChanged: onToggleAudio,
          ),
      ],
    );

    final updateButton = mapping.updateAvailable
        ? AppButton(
            size: settingsButtonSize(),
            mainAxisSize: MainAxisSize.min,
            shrinkContent: true,
            onPress: attachBusy ? null : onUpdate,
            child: Text(
              l10n.commonUpdate,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          )
        : null;

    final more = MixarMenuAnchor(
      dialogTitle: name,
      minWidth: 240,
      menuBuilder: (context, controller) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MixarMenuLabel(
            child: Text(l10n.settingsControllersMappingId(mapping.id)),
          ),
          MixarMenuLabel(
            child: Text(l10n.settingsControllersDeviceId(mapping.deviceId)),
          ),
          MixarMenuItem(
            enabled: !attachBusy,
            onPress: () {
              controller.hide();
              onUpdate();
            },
            title: Text(l10n.settingsControllersRestoreShipped),
          ),
        ],
      ),
      childBuilder: (context, controller) => AppButton.icon(
        variant: .ghost,
        size: settingsButtonSize(),
        semanticsLabel: l10n.settingsControllersMoreActions,
        onPress: controller.toggle,
        onSecondaryPress: controller.toggle,
        child: const Icon(LucideIcons.ellipsis, size: 18),
      ),
    );

    final controls = [if (updateButton != null) updateButton, toggles, more];

    return LayoutBuilder(
      builder: (context, constraints) {
        final narrow = constraints.maxWidth < _kStackBreakpoint;
        final content = narrow
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 10,
                children: [
                  leading,
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: controls,
                  ),
                ],
              )
            : Row(
                spacing: 8,
                children: [
                  Expanded(child: leading),
                  const SizedBox(width: 4),
                  ...controls,
                ],
              );
        return ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 68),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: kSettingsRowSideInset,
              vertical: 16,
            ),
            child: content,
          ),
        );
      },
    );
  }
}
