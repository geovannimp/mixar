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
      final image = await boundary.toImage();
      try {
        final pixels = (await image.toByteData())!;
        Color colorAt(int x, int y) {
          final rgba = pixels.getUint32(4 * (y * image.width + x));
          return Color(((rgba & 0xff) << 24) | (rgba >> 8));
        }

        expect(image.width, side);
        final centerX = image.width ~/ 2;
        final centerY = image.height ~/ 2;
        expect(
          colorAt((side * 0.05).round(), centerY),
          turns == trackTurns ? accent : MixarZinc.s700,
          reason: 'visible rim',
        );
        for (final x in [1, side - 2]) {
          for (final y in [9, image.height - 10]) {
            expect(colorAt(x, y).a, 0, reason: 'transparent corner');
          }
        }
        final quarterSide = (side * 0.25).round();
        expect(colorAt(centerX, centerY + quarterSide), theme.colors.card);
        if (turns > 0) {
          final diagonal = (side * 0.32).round();
          expect(colorAt(centerX + diagonal, centerY - diagonal), accent);
          // A whole revolution leaves the needle at 12 o’clock.
          expect(
            colorAt(centerX, centerY - quarterSide),
            theme.colors.foreground,
          );
          expect(colorAt(centerX, 9), accent, reason: 'touch bezel');
        }
      } finally {
        image.dispose();
      }
    });
  }
}
