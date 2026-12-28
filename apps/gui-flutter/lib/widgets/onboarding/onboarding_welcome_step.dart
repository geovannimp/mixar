import 'package:flutter/widgets.dart';
import 'package:gui_flutter/l10n/app_localizations.dart';
import 'package:gui_flutter/widgets/onboarding/onboarding_body.dart';
import 'package:gui_flutter/widgets/onboarding/onboarding_floating_hero.dart';

export 'package:gui_flutter/widgets/onboarding/onboarding_floating_hero.dart';

/// Step 1: what Mixar is, as a drifting word cloud behind a centred welcome.
class OnboardingWelcomeStep extends StatelessWidget {
  const new({this.appTitle, super.key});

  /// Kept for the page's API parity; the localised headline already names it.
  final String? appTitle;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Stack(
      fit: StackFit.expand,
      children: [
        const Positioned.fill(
          child: IgnorePointer(child: OnboardingFloatingHero()),
        ),
        OnboardingBody(
          emphasis: true,
          title: l10n.onboardingWelcomeTitle,
          description: l10n.onboardingWelcomeBody,
          child: const SizedBox.shrink(),
        ),
      ],
    );
  }
}
