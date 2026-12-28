import 'package:flutter/widgets.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// Privacy opt-out picture: a large accent `shield-check` glyph.
class OnboardingPrivacyShieldPicture extends StatelessWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context) {
    final color = context.theme.colors.primary;
    return ExcludeSemantics(
      child: Center(
        child: AspectRatio(
          aspectRatio: 372 / 200,
          child: FittedBox(
            child: SizedBox(
              width: 372,
              height: 200,
              child: Stack(
                children: [
                  Positioned(
                    left: 142,
                    top: 56,
                    width: 88,
                    height: 88,
                    child: Icon(
                      LucideIcons.shieldCheck,
                      size: 88,
                      color: color,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
