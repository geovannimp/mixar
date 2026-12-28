import 'package:flutter/widgets.dart';
import 'package:gui_flutter/core/utils/settings_defaults.dart';
import 'package:gui_flutter/l10n/app_localizations.dart';
import 'package:gui_flutter/src/rust/api/controller.dart';
import 'package:gui_flutter/src/rust/api/settings.dart';
import 'package:gui_flutter/widgets/onboarding/onboarding_ui.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// Step 3: trust a detected controller so it connects on its own from now on.
///
/// Only shown when the host reported at least one MIDI input; [controllers] is
/// never empty here. Trust is a real settings write
/// (`trustedControllerDeviceIds`), which the mixer uses when it starts the
/// controller host.
class OnboardingControllersStep extends StatelessWidget {
  const new({
    required this.draft,
    required this.controllers,
    required this.onChanged,
    super.key,
  });

  final AppSettings draft;
  final List<DetectedController> controllers;
  final ValueChanged<AppSettings> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = context.theme;
    final layout = context.onboardingLayout;

    final tiles = <Widget>[
      for (final controller in controllers) _controllerTile(l10n, controller),
    ];

    final choices = switch (layout) {
      OnboardingLayoutMode.wide => Wrap(
        alignment: WrapAlignment.center,
        spacing: 24,
        runSpacing: 24,
        children: tiles,
      ),
      OnboardingLayoutMode.narrow => Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 12,
        children: tiles,
      ),
      OnboardingLayoutMode.short => LayoutBuilder(
        builder: (context, constraints) {
          final count = controllers.length;
          final columns = count < 3 ? count : 3;
          final width = (constraints.maxWidth - 24 * (columns - 1)) / columns;
          return Wrap(
            alignment: WrapAlignment.center,
            spacing: 24,
            runSpacing: 24,
            children: [
              for (final controller in controllers)
                _controllerTile(l10n, controller, width: width),
            ],
          );
        },
      ),
    };

    return OnboardingBody(
      title: l10n.onboardingControllersTitle,
      description: l10n.onboardingControllersDetected(controllers.length),
      footnote: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: Text(
          l10n.onboardingControllersMappings,
          textAlign: TextAlign.center,
          style: theme.typography.body.sm.copyWith(
            color: theme.colors.mutedForeground,
            height: 1.4,
          ),
        ),
      ),
      child: choices,
    );
  }

  Widget _controllerTile(
    AppLocalizations l10n,
    DetectedController controller, {
    double? width,
  }) {
    final trusted = _isTrusted(controller);
    final canTrust = controller.deviceId != null;
    // The raw ALSA port name ("DDJ-400:DDJ-400 MIDI 1 36:0") means nothing to
    // a person; the mapping's display name is the device they own.
    final name = controller.mappingName ?? controller.portName;
    return OnboardingChoiceTile(
      title: name,
      subtitle: trusted
          ? l10n.onboardingControllersTrustedSubtitle
          : l10n.onboardingControllersUntrustedSubtitle,
      preview: const OnboardingControllerPicture(),
      leadingIcon: LucideIcons.usb,
      selected: trusted,
      width: width,
      onPress: canTrust
          ? () => onChanged(_withTrust(controller, !trusted))
          : null,
    );
  }

  bool _isTrusted(DetectedController controller) {
    final deviceId = controller.deviceId;
    return deviceId != null &&
        draft.trustedControllerDeviceIds.contains(deviceId);
  }

  AppSettings _withTrust(DetectedController controller, bool trusted) {
    final deviceId = controller.deviceId;
    if (deviceId == null) {
      return draft;
    }
    final ids = [...draft.trustedControllerDeviceIds]
      ..removeWhere((id) => id == deviceId);
    if (trusted) {
      ids.add(deviceId);
    }
    return copyAppSettings(draft, trustedControllerDeviceIds: ids);
  }
}
