import 'package:flutter/widgets.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

export 'package:gui_flutter/widgets/onboarding/onboarding_folder_picture.dart';
export 'package:gui_flutter/widgets/onboarding/onboarding_icon_picture.dart';
export 'package:gui_flutter/widgets/onboarding/onboarding_library_picture.dart';
export 'package:gui_flutter/widgets/onboarding/onboarding_privacy_share_picture.dart';
export 'package:gui_flutter/widgets/onboarding/onboarding_privacy_shield_picture.dart';

/// Controller picture shared by every detected model: a disc, a mixer strip
/// and another disc in muted foreground ink.
///
/// Painted at its 372 x 200 canonical positions and scaled to fit the tile's
/// preview box, so a card shows the large 72/64/72 glyphs and a row shows the
/// same arrangement at 26/23/26.
class OnboardingControllerPicture extends StatelessWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context) {
    final color = context.theme.colors.mutedForeground;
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
                    left: 62,
                    top: 64,
                    width: 72,
                    height: 72,
                    child: Icon(LucideIcons.disc3, size: 72, color: color),
                  ),
                  Positioned(
                    left: 154,
                    top: 68,
                    width: 64,
                    height: 64,
                    child: Icon(
                      LucideIcons.slidersVertical,
                      size: 64,
                      color: color,
                    ),
                  ),
                  Positioned(
                    left: 238,
                    top: 64,
                    width: 72,
                    height: 72,
                    child: Icon(LucideIcons.disc3, size: 72, color: color),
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
