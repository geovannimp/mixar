import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:gui_flutter/core/theme/mixar_accent.dart';
import 'package:gui_flutter/core/theme/mixar_palette.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';

/// Plain-block picture of the app used by the appearance step's theme cards.
///
/// Always paints the same 372 x 200 layout and scales to whatever preview box
/// it is given (the card's 372 x 200 preview or a row's 134 x 88 strip). Each
/// half is painted from a real [MixarThemeData] for [accentPalette], so the
/// picture follows the current accent and a "System" card can show a dark
/// left half and a light right half.
class OnboardingAppPicture extends StatelessWidget {
  const new({
    required this.accentPalette,
    this.brightness = Brightness.light,
    this.systemSplit = false,
    super.key,
  });

  final MixarAccentPalette accentPalette;

  /// Theme half painted when [systemSplit] is false.
  final Brightness brightness;

  /// Paints the dark theme on the left half and the light theme on the right.
  final bool systemSplit;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: CustomPaint(
        painter: OnboardingAppPicturePainter(
          accentPalette: accentPalette,
          brightness: brightness,
          systemSplit: systemSplit,
        ),
        child: const SizedBox.expand(),
      ),
    );
  }
}

/// Paints the [OnboardingAppPicture] blocks.
class OnboardingAppPicturePainter extends CustomPainter {
  const new({
    required this.accentPalette,
    required this.brightness,
    required this.systemSplit,
  });

  final MixarAccentPalette accentPalette;
  final Brightness brightness;
  final bool systemSplit;

  static const _width = 372.0;
  static const _height = 200.0;

  static const _topWave = <double>[
    8, 14, 22, 16, 10, 18, 24, 18, 12, 8, 8, 14, //
    22, 16, 10, 18, 24, 18, 12, 8, 8, 14, 22, 16,
  ];
  static const _bottomWave = <double>[
    10, 18, 24, 18, 12, 8, 8, 14, 22, 16, 10, 18, //
    24, 18, 12, 8, 8, 14, 22, 16, 10, 18, 24, 18,
  ];

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) {
      return;
    }
    final scale = math.min(size.width / _width, size.height / _height);
    final dx = (size.width - _width * scale) / 2;
    final dy = (size.height - _height * scale) / 2;
    canvas
      ..save()
      ..clipRect(Offset.zero & size)
      ..translate(dx, dy)
      ..scale(scale);
    if (systemSplit) {
      _paintHalf(
        canvas,
        const Rect.fromLTWH(0, 0, _width / 2, _height),
        MixarThemeData.of(accentPalette, Brightness.dark),
      );
      _paintHalf(
        canvas,
        const Rect.fromLTWH(_width / 2, 0, _width / 2, _height),
        MixarThemeData.of(accentPalette, Brightness.light),
      );
    } else {
      _paintPicture(canvas, MixarThemeData.of(accentPalette, brightness));
    }
    canvas.restore();
  }

  void _paintHalf(Canvas canvas, Rect clip, MixarThemeData theme) {
    canvas
      ..save()
      ..clipRect(clip);
    _paintPicture(canvas, theme);
    canvas.restore();
  }

  void _paintPicture(Canvas canvas, MixarThemeData theme) {
    final colors = theme.colors;
    final dark = colors.brightness == Brightness.dark;
    final glyph = dark ? MixarZinc.s600 : MixarBone.s400;
    final faint = dark ? MixarZinc.s500 : MixarBone.s400;

    // Base canvas.
    _block(canvas, 0, 0, _width, _height, colors.background);

    // Library area: sidebar, list panel, selected row wash and three rows.
    _block(canvas, 8, 158, 70, 42, colors.card);
    _block(canvas, 82, 158, 282, 42, colors.card);
    _block(canvas, 82, 158, 282, 14, colors.primaryTint);
    for (var row = 0; row < 3; row++) {
      final selected = row == 0;
      final top = 163.0 + row * 14;
      _block(
        canvas,
        88,
        top - 2,
        8,
        8,
        selected ? colors.primary : glyph,
        radius: 2,
      );
      _block(
        canvas,
        102,
        top,
        60,
        4,
        selected ? colors.foreground : colors.mutedForeground,
        radius: 2,
      );
      _block(canvas, 14, top, 40, 4, faint, radius: 2);
      _block(canvas, 330, top, 24, 4, faint, radius: 2);
    }

    // Mixer strip.
    _block(canvas, 154, 80, 64, 72, colors.card, radius: 4);
    _block(canvas, 168, 88, 3, 50, glyph, radius: 1);
    _block(canvas, 201, 88, 3, 50, glyph, radius: 1);
    _block(canvas, 163, 102, 13, 6, colors.primary, radius: 2);
    _block(canvas, 196, 118, 13, 6, colors.primary, radius: 2);
    _block(canvas, 166, 144, 40, 3, glyph, radius: 1);

    // Left deck.
    _block(canvas, 8, 80, 140, 72, colors.card, radius: 4);
    _block(canvas, 14, 86, 14, 14, glyph, radius: 2);
    _block(canvas, 33, 88, 44, 4, colors.foreground, radius: 2);
    _block(canvas, 33, 95, 28, 3, faint, radius: 2);
    for (var row = 0; row < 2; row++) {
      for (var column = 0; column < 4; column++) {
        _block(
          canvas,
          14 + column * 32.5,
          106 + row * 14,
          29,
          11,
          glyph,
          radius: 2,
        );
      }
    }
    _block(canvas, 14, 137, 62, 10, colors.secondary, radius: 5);
    _block(canvas, 80, 137, 62, 10, colors.primary, radius: 5);

    // Right deck.
    _block(canvas, 224, 80, 140, 72, colors.card, radius: 4);
    _block(canvas, 230, 86, 14, 14, glyph, radius: 2);
    _block(canvas, 249, 88, 44, 4, colors.foreground, radius: 2);
    _block(canvas, 249, 95, 28, 3, faint, radius: 2);
    for (var row = 0; row < 2; row++) {
      for (var column = 0; column < 4; column++) {
        _block(
          canvas,
          230 + column * 32.5,
          106 + row * 14,
          29,
          11,
          glyph,
          radius: 2,
        );
      }
    }
    _block(canvas, 230, 137, 62, 10, colors.secondary, radius: 5);
    _block(canvas, 296, 137, 62, 10, colors.primary, radius: 5);

    // Two waveform strips.
    _waves(canvas, _topWave, 32, glyph);
    _waves(canvas, _bottomWave, 60, glyph);

    // Top bar.
    _block(canvas, 0, 0, _width, 14, colors.card);
    _block(canvas, 330, 4, 24, 6, colors.primary, radius: 3);
    _block(canvas, 168, 5, 36, 4, faint, radius: 2);
  }

  void _waves(
    Canvas canvas,
    List<double> heights,
    double centerY,
    Color color,
  ) {
    for (var i = 0; i < heights.length; i++) {
      final height = heights[i];
      _block(
        canvas,
        9 + i * 15,
        centerY - height / 2,
        8,
        height,
        color,
        radius: 4,
      );
    }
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
  bool shouldRepaint(OnboardingAppPicturePainter oldDelegate) =>
      oldDelegate.accentPalette != accentPalette ||
      oldDelegate.brightness != brightness ||
      oldDelegate.systemSplit != systemSplit;
}
