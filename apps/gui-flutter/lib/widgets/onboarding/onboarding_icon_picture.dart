import 'package:flutter/widgets.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';

/// One accent glyph centered in the 372 x 200 preview canvas, scaled to fit
/// whatever box the choice tile gives it (a card preview or a row strip).
class OnboardingIconPicture extends StatelessWidget {
  const new({
    required this.icon,
    required this.iconSize,
    required this.left,
    required this.top,
    super.key,
  });

  final IconData icon;
  final double iconSize;
  final double left;
  final double top;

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
                    left: left,
                    top: top,
                    width: iconSize,
                    height: iconSize,
                    child: Icon(icon, size: iconSize, color: color),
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
