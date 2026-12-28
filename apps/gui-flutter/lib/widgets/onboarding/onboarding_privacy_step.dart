import 'package:flutter/widgets.dart';
import 'package:gui_flutter/core/utils/settings_defaults.dart';
import 'package:gui_flutter/l10n/app_localizations.dart';
import 'package:gui_flutter/src/rust/api/settings.dart';
import 'package:gui_flutter/widgets/onboarding/onboarding_ui.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// Step 5: the analytics consent as one explicit choice, defaulting to
/// private.
class OnboardingPrivacyStep extends StatelessWidget {
  const new({required this.draft, required this.onChanged, super.key});

  final AppSettings draft;
  final ValueChanged<AppSettings> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = context.theme;
    final layout = context.onboardingLayout;
    final enabled = draft.analyticsEnabled;

    final tiles = <Widget>[
      OnboardingChoiceTile(
        title: l10n.onboardingPrivacyShareNothingTitle,
        subtitle: l10n.onboardingPrivacyShareNothingSubtitle,
        leadingIcon: LucideIcons.shieldCheck,
        preview: const OnboardingPrivacyShieldPicture(),
        selected: !enabled,
        onPress: () =>
            onChanged(copyAppSettings(draft, analyticsEnabled: false)),
      ),
      OnboardingChoiceTile(
        title: l10n.onboardingPrivacyShareAnonymousTitle,
        subtitle: l10n.onboardingPrivacyShareAnonymousSubtitle,
        leadingIcon: LucideIcons.chartColumn,
        preview: const OnboardingPrivacySharePicture(),
        selected: enabled,
        onPress: () =>
            onChanged(copyAppSettings(draft, analyticsEnabled: true)),
      ),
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
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: tiles,
      ),
      OnboardingLayoutMode.short => Row(
        spacing: 12,
        children: [for (final tile in tiles) Expanded(child: tile)],
      ),
    };

    return OnboardingBody(
      title: l10n.onboardingPrivacyTitle,
      description: l10n.onboardingPrivacyBody,
      footnote: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: Text(
          l10n.onboardingPrivacyFootnote,
          textAlign: TextAlign.center,
          style: theme.typography.body.sm.copyWith(
            color: theme.colors.mutedForeground,
            height: 1.5,
          ),
        ),
      ),
      child: choices,
    );
  }
}
