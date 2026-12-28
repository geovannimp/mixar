import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:gui_flutter/core/theme/mixar_palette.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';

const double _pictureWidth = 372;
const double _pictureHeight = 200;

/// Library import picture: four list rows, the first highlighted with the
/// accent. Same picture for Rekordbox and Mixxx.
class OnboardingLibraryPicture extends StatelessWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = context.theme.colors;
    final brightness = colors.brightness;
    final glyph = brightness == Brightness.dark
        ? MixarZinc.s600
        : MixarBone.s400;
    final faint = brightness == Brightness.dark
        ? MixarZinc.s500
        : MixarBone.s400;
    return ExcludeSemantics(
      child: CustomPaint(
        painter: OnboardingLibraryPicturePainter(
          card: colors.card,
          highlight: colors.primaryTint,
          primary: colors.primary,
          foreground: colors.foreground,
          muted: colors.mutedForeground,
          glyph: glyph,
          faint: faint,
        ),
        child: const SizedBox.expand(),
      ),
    );
  }
}

/// Paints the [OnboardingLibraryPicture] blocks.
class OnboardingLibraryPicturePainter extends CustomPainter {
  const new({
    required this.card,
    required this.highlight,
    required this.primary,
    required this.foreground,
    required this.muted,
    required this.glyph,
    required this.faint,
  });

  final Color card;
  final Color highlight;
  final Color primary;
  final Color foreground;
  final Color muted;
  final Color glyph;
  final Color faint;

  static const _rows = <({double titleWidth, double rightBarY})>[
    (titleWidth: 96, rightBarY: 43),
    (titleWidth: 74, rightBarY: 79),
    (titleWidth: 110, rightBarY: 115),
    (titleWidth: 84, rightBarY: 151),
  ];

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
    for (var index = 0; index < _rows.length; index++) {
      final row = _rows[index];
      final selected = index == 0;
      final top = 32.0 + index * 36;
      _block(canvas, 60, top, 252, 28, selected ? highlight : card, radius: 4);
      _block(
        canvas,
        66,
        top + 6,
        16,
        16,
        selected ? primary : glyph,
        radius: 2,
      );
      _block(
        canvas,
        92,
        top + 8,
        row.titleWidth,
        5,
        selected ? foreground : muted,
        radius: 2,
      );
      _block(canvas, 92, top + 17, 50, 4, faint, radius: 2);
      _block(canvas, 274, row.rightBarY, 28, 5, faint, radius: 2);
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
  bool shouldRepaint(OnboardingLibraryPicturePainter oldDelegate) =>
      oldDelegate.card != card ||
      oldDelegate.highlight != highlight ||
      oldDelegate.primary != primary ||
      oldDelegate.foreground != foreground ||
      oldDelegate.muted != muted ||
      oldDelegate.glyph != glyph ||
      oldDelegate.faint != faint;
}
