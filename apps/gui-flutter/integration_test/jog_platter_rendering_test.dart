import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gui_flutter/core/theme/deck_accent.dart';
import 'package:gui_flutter/core/theme/mixar_palette.dart';
import 'package:gui_flutter/core/utils/jog_ticks.dart';
import 'package:gui_flutter/widgets/mixer/jog_platter.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  // The native renderer matters: the OpenGL Impeller circle shader can
  // overflow at these sizes even when a software-rendered widget test passes.
  const initialSide = 406;
  const largeSide = 627;
  const trackTurns = 4;
  for (final (side, turns) in [
    (initialSide, 0),
    (largeSide, 0),
    (largeSide, 1),
    (largeSide, trackTurns),
  ]) {
    testWidgets('jog platter at $side px and $turns/$trackTurns progress', (
      tester,
    ) async {
      final theme = MixarThemeData.dark();
      final accent = deckInk(DeckAccent.a, Brightness.dark);
      final capture = GlobalKey();
      final revolutionMs = vinylRevolutionMs().round();
      await tester.binding.setSurfaceSize(const Size(800, 700));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      // Resize the same widget in the large cases rather than remounting it.
      for (final width in [initialSide, if (side != initialSide) side]) {
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: MixarTheme(
              data: theme,
              child: Center(
                child: RepaintBoundary(
                  key: capture,
                  child: SizedBox(
                    width: width.toDouble(),
                    child: JogPlatter(
                      accent: DeckAccent.a,
                      playing: false,
                      hasTrack: turns > 0,
                      jogTouching: turns > 0,
                      positionMs: revolutionMs * turns,
                      durationMs: revolutionMs * trackTurns,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      }
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(capture),
      );
      // toImage defaults to a 1:1 capture regardless of device pixel ratio.
      final image = await boundary.toImage();
      try {
        final pixels = (await image.toByteData(
          format: ui.ImageByteFormat.rawStraightRgba,
        ))!;
        Color colorAt(int x, int y) {
          final offset = 4 * (y * image.width + x);
          return Color.fromARGB(
            pixels.getUint8(offset + 3),
            pixels.getUint8(offset),
            pixels.getUint8(offset + 1),
            pixels.getUint8(offset + 2),
          );
        }

        // Allow two byte values of difference for renderer rounding.
        Matcher matchesPixel(Color color) =>
            isSameColorAs(color, threshold: 2 / 255);

        const verticalPadding = 8;
        const topSampleY = verticalPadding + 1;
        expect(image.width, side);
        expect(image.height, side + 2 * verticalPadding);
        final centerX = image.width ~/ 2;
        final centerY = image.height ~/ 2;
        final rimSampleX = (side * 0.05).round();
        expect(
          colorAt(rimSampleX, centerY),
          matchesPixel(turns == trackTurns ? accent : MixarZinc.s700),
          reason: 'visible rim',
        );
        for (final x in [1, side - 2]) {
          for (final y in [topSampleY, image.height - 1 - topSampleY]) {
            expect(colorAt(x, y).a, 0, reason: 'transparent corner');
          }
        }
        final faceSampleOffset = (side * 0.25).round();
        expect(
          colorAt(centerX, centerY + faceSampleOffset),
          matchesPixel(theme.colors.card),
        );
        if (turns > 0) {
          final elapsedSampleOffset = (side * 0.32).round();
          expect(
            colorAt(
              centerX + elapsedSampleOffset,
              centerY - elapsedSampleOffset,
            ),
            matchesPixel(accent),
          );
          // A whole revolution leaves the needle at 12 o’clock.
          expect(
            colorAt(centerX, centerY - faceSampleOffset),
            matchesPixel(theme.colors.foreground),
          );
          expect(
            colorAt(centerX, topSampleY),
            matchesPixel(accent),
            reason: 'touch bezel',
          );
        }
      } finally {
        image.dispose();
      }
    });
  }
}
