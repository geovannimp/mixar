import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:gui_flutter/core/theme/mixar_palette.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';

const double _pictureWidth = 372;
const double _pictureHeight = 200;

/// Privacy share picture: six bars on a baseline, the rightmost bar accent.
class OnboardingPrivacySharePicture extends StatelessWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = context.theme.colors;
    final glyph = colors.brightness == Brightness.dark
        ? MixarZinc.s600
        : MixarBone.s400;
    return ExcludeSemantics(
      child: CustomPaint(
        painter: OnboardingPrivacySharePicturePainter(
          primary: colors.primary,
          glyph: glyph,
        ),
        child: const SizedBox.expand(),
      ),
    );
  }
}

/// Paints the [OnboardingPrivacySharePicture] bars and baseline.
class OnboardingPrivacySharePicturePainter extends CustomPainter {
  const new({required this.primary, required this.glyph});

  final Color primary;
  final Color glyph;

  static const _heights = <double>[40, 66, 52, 88, 74, 108];

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) {
      return;
    }
    final scale = math.min(
      size.width / _pictureWidth,
      size.height / _pictureHeight,
    );
    final dx = (size.width - _pictureWidth * scale) / 2;
    final dy = (size.height - _pictureHeight * scale) / 2;
    canvas
      ..save()
      ..clipRect(Offset.zero & size)
      ..translate(dx, dy)
      ..scale(scale);
    _block(canvas, 90, 158, 192, 3, glyph, radius: 1);
    for (var index = 0; index < _heights.length; index++) {
      final height = _heights[index];
      final last = index == _heights.length - 1;
      _block(
        canvas,
        98 + index * 30,
        154 - height,
        20,
        height,
        last ? primary : glyph,
        radius: 4,
      );
    }
    canvas.restore();
  }

  void _block(
    Canvas canvas,
    double x,
    double y,
    double width,
    double height,
    Color color, {
    double radius = 0,
  }) {
    final paint = Paint()..color = color;
    final rect = Rect.fromLTWH(x, y, width, height);
    if (radius <= 0) {
      canvas.drawRect(rect, paint);
      return;
    }
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, Radius.circular(radius)),
      paint,
    );
  }

  @override
  bool shouldRepaint(OnboardingPrivacySharePicturePainter oldDelegate) =>
      oldDelegate.primary != primary || oldDelegate.glyph != glyph;
}
