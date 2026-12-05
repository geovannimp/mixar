import 'package:flutter_test/flutter_test.dart';
import 'package:gui_flutter/core/theme/material_theme.dart';
import 'package:gui_flutter/widgets/mixer/pads/pad_grid.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('PadGrid rejects wrong child counts', () {
    expect(
      () => PadGrid(children: const [SizedBox(), SizedBox()]),
      throwsArgumentError,
    );
    expect(
      () =>
          PadGrid(children: List<Widget>.generate(8, (_) => const SizedBox())),
      returnsNormally,
    );
  });

  Future<void> pumpGrid(
    WidgetTester tester, {
    required Size size,
    double devicePixelRatio = 1.0,
  }) async {
    // The test surface is 800 x 600 by default; a wider pane needs a wider one.
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = devicePixelRatio;
    addTearDown(tester.view.reset);
    final theme = MixarThemeData.dark();
    await tester.pumpWidget(
      MaterialApp(
        theme: materialUiThemeFromMixar(theme),
        builder: (context, child) => MixarTheme(data: theme, child: child!),
        home: Scaffold(
          body: SizedBox(
            width: size.width,
            height: size.height,
            child: PadGrid(
              children: [
                for (var i = 0; i < 8; i++)
                  ColoredBox(
                    key: Key('pad-$i'),
                    color: const Color(0xFF111111),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<List<Rect>> pumpPads(
    WidgetTester tester, {
    required Size size,
    double devicePixelRatio = 1.0,
  }) async {
    await pumpGrid(tester, size: size, devicePixelRatio: devicePixelRatio);
    return [
      for (var i = 0; i < 8; i++) tester.getRect(find.byKey(Key('pad-$i'))),
    ];
  }

  testWidgets('pads stay square with 8 px gaps and a centered grid', (
    tester,
  ) async {
    final rects = await pumpPads(tester, size: const Size(400, 300));

    // The pane fits four 90 px columns with the roomy 8 px gaps and inset.
    for (final rect in rects) {
      expect(rect.width, closeTo(90, 0.5));
      expect(rect.height, closeTo(90, 0.5));
    }
    expect(rects[0].left, closeTo(8, 0.5));
    expect(rects[1].left - rects[0].right, closeTo(8, 0.5));
    expect(rects[2].left - rects[1].right, closeTo(8, 0.5));
    expect(rects[3].left - rects[2].right, closeTo(8, 0.5));
    expect(rects[3].right, closeTo(392, 0.5));
    expect(rects[4].top - rects[0].bottom, closeTo(8, 0.5));
    expect(rects[4].left, closeTo(rects[0].left, 0.01));
    // Two centred rows: the block stays in the middle of the pane.
    expect((rects[0].top + rects[7].bottom) / 2, closeTo(150, 0.5));
  });

  testWidgets('a wide pane keeps the pads square instead of stretching them', (
    tester,
  ) async {
    final rects = await pumpPads(tester, size: const Size(1000, 300));
    for (final rect in rects) {
      expect(rect.width, closeTo(138, 0.5));
      expect(rect.height, closeTo(138, 0.5));
    }
    expect(rects[1].left - rects[0].right, closeTo(8, 0.5));
    expect(rects[4].top - rects[0].bottom, closeTo(8, 0.5));
    // The square block stays centred, leaving the extra width on both sides.
    expect(rects[0].left, closeTo(212, 0.5));
    expect(rects[3].right, closeTo(788, 0.5));
  });

  testWidgets('a tall narrow pane keeps the pads square and centered', (
    tester,
  ) async {
    final rects = await pumpPads(tester, size: const Size(200, 400));
    for (final rect in rects) {
      expect(rect.width, closeTo(40, 0.5));
      expect(rect.height, closeTo(40, 0.5));
    }
    expect(rects[0].left, closeTo(8, 0.5));
    expect((rects[0].top + rects[7].bottom) / 2, closeTo(200, 0.5));
  });

  testWidgets('a short pane keeps 24 px pads and scrolls to the second row', (
    tester,
  ) async {
    final rects = await pumpPads(tester, size: const Size(400, 30));
    for (final rect in rects) {
      expect(rect.width, closeTo(24, 0.5));
      expect(rect.height, closeTo(24, 0.5));
    }

    final scrollable = tester.state<ScrollableState>(
      find
          .descendant(
            of: find.byType(PadGrid),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    expect(scrollable.position.maxScrollExtent, greaterThan(0));
    scrollable.position.jumpTo(scrollable.position.maxScrollExtent);
    await tester.pumpAndSettle();

    expect(
      tester.getRect(find.byKey(const Key('pad-7'))).bottom,
      lessThanOrEqualTo(30.5),
    );
  });

  testWidgets(
    'an ultra-narrow pane shrinks gaps and inset, never overflowing',
    (tester) async {
      for (final size in const [Size(80, 80), Size(120, 60), Size(28, 200)]) {
        final rects = await pumpPads(tester, size: size);
        expect(tester.takeException(), isNull, reason: '$size');
        for (final rect in rects) {
          expect(rect.width, closeTo(rect.height, 0.01), reason: '$size');
          expect(rect.width, greaterThan(0), reason: '$size');
          expect(
            rect.right,
            lessThanOrEqualTo(size.width + 0.5),
            reason: '$size',
          );
        }
        // Four columns still fit, in order, with no negative gap.
        for (var column = 1; column < 4; column++) {
          expect(
            rects[column].left,
            greaterThanOrEqualTo(rects[column - 1].right - 0.5),
            reason: '$size',
          );
        }
      }
    },
  );

  testWidgets('a fractional pane lays the square grid out without overflow', (
    tester,
  ) async {
    final rects = await pumpPads(tester, size: const Size(290, 260));
    expect(tester.takeException(), isNull);
    for (final rect in rects) {
      expect(rect.width, closeTo(62.5, 0.5));
      expect(rect.height, closeTo(62.5, 0.5));
    }
    expect(rects[4].top - rects[0].bottom, closeTo(8, 0.01));
  });

  testWidgets('a pane narrower than one device pixel paints nothing', (
    tester,
  ) async {
    for (final width in [0.0, 0.5]) {
      await pumpGrid(tester, size: Size(width, 200));
      expect(tester.takeException(), isNull, reason: 'width $width');
      expect(find.byKey(const Key('pad-0')), findsNothing);
    }
  });
}
