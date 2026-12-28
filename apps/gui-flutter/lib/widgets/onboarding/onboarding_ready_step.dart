import 'package:flutter/widgets.dart';
import 'package:gui_flutter/l10n/app_localizations.dart';
import 'package:gui_flutter/widgets/onboarding/onboarding_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// Last step: setup is done, here are three things to know before mixing.
class OnboardingReadyStep extends StatelessWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final layout = context.onboardingLayout;
    final tips = <(IconData, String, String)>[
      (
        LucideIcons.disc3,
        l10n.onboardingTipLoadTitle,
        l10n.onboardingTipLoadBody,
      ),
      (
        LucideIcons.activity,
        l10n.onboardingTipAnalyzeTitle,
        l10n.onboardingTipAnalyzeBody,
      ),
      (
        LucideIcons.settings2,
        l10n.onboardingTipSettingsTitle,
        l10n.onboardingTipSettingsBody,
      ),
    ];

    final content = layout == OnboardingLayoutMode.wide
        ? Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 56,
            children: [
              for (final tip in tips)
                OnboardingTipRow(
                  icon: tip.$1,
                  title: tip.$2,
                  subtitle: tip.$3,
                  column: true,
                ),
            ],
          )
        : Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 32,
            children: [
              for (final tip in tips)
                OnboardingTipRow(icon: tip.$1, title: tip.$2, subtitle: tip.$3),
            ],
          );

    return OnboardingBody(
      title: l10n.onboardingReadyTitle,
      description: l10n.onboardingReadyBody,
      child: content,
    );
  }
}
