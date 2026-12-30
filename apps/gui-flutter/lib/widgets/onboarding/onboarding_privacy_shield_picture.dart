import 'package:flutter/widgets.dart';
import 'package:gui_flutter/widgets/onboarding/onboarding_icon_picture.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// Privacy opt-out picture: a large accent `shield-check` glyph.
class OnboardingPrivacyShieldPicture extends StatelessWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context) {
    return const OnboardingIconPicture(
      icon: LucideIcons.shieldCheck,
      iconSize: 88,
      left: 142,
      top: 56,
    );
  }
}
