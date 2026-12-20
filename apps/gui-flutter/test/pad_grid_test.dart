import 'package:flutter_test/flutter_test.dart';
import 'package:gui_flutter/core/theme/material_theme.dart';
import 'package:gui_flutter/widgets/mixer/pads/pad_face.dart';
import 'package:gui_flutter/widgets/mixer/pads/pad_grid.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:material_ui/material_ui.dart';

import 'support/pad_finders.dart';

void main() {
  test('PadGrid rejects wrong child counts', () {
    expect(
      () => PadGrid(inset: 0, children: const [SizedBox(), SizedBox()]),
      throwsArgumentError,
    );
    expect(
      () => PadGrid(
        inset: 0,
        children: List<Widget>.generate(8, (_) => const SizedBox()),
      ),
      returnsNormally,
    );
  });

  Future<void> pumpGrid(
    WidgetTester tester, {
    required Size size,
    double devicePixelRatio = 1.0,
    double inset = 0,
    double? leadingInset,
    double? trailingInset,
    List<Widget>? children,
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
              inset: inset,
              leadingInset: leadingInset,
              trailingInset: trailingInset,
              children:
                  children ??
                  [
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
    double inset = 0,
    double? leadingInset,
    double? trailingInset,
  }) async {
    await pumpGrid(
      tester,
      size: size,
      devicePixelRatio: devicePixelRatio,
      inset: inset,
      leadingInset: leadingInset,
      trailingInset: trailingInset,
    );
    return [
      for (var i = 0; i < 8; i++) tester.getRect(find.byKey(Key('pad-$i'))),
    ];
  }

  testWidgets('pads expand to fill the pane with 8 px gaps and no inset', (
    tester,
  ) async {
    final rects = await pumpPads(tester, size: const Size(320, 120));

    // Four columns of (320 - 3*8)/4 = 74 px and two rows of (120 - 8)/2 = 56.
    for (final rect in rects) {
      expect(rect.width, closeTo(74, 0.5));
      expect(rect.height, closeTo(56, 0.5));
    }
    expect(rects[1].left - rects[0].right, closeTo(8, 0.5));
    expect(rects[2].left - rects[1].right, closeTo(8, 0.5));
    expect(rects[3].left - rects[2].right, closeTo(8, 0.5));
    expect(rects[4].top - rects[0].bottom, closeTo(8, 0.5));
    expect(rects[4].left, closeTo(rects[0].left, 0.01));

    // No outer inset: the grid is flush with the pane on every edge.
    expect(rects[0].left, closeTo(0, 0.5));
    expect(rects[0].top, closeTo(0, 0.5));
    expect(rects[3].right, closeTo(320, 0.5));
    expect(rects[7].bottom, closeTo(120, 0.5));
  });

  testWidgets('a wide pane gives wide pads', (tester) async {
    final rects = await pumpPads(tester, size: const Size(1000, 300));
    for (final rect in rects) {
      expect(rect.width, closeTo(244, 0.5));
      expect(rect.height, closeTo(146, 0.5));
      expect(rect.width, greaterThan(rect.height));
    }
    expect(rects[1].left - rects[0].right, closeTo(8, 0.5));
    expect(rects[4].top - rects[0].bottom, closeTo(8, 0.5));
    expect(rects[0].left, closeTo(0, 0.5));
    expect(rects[3].right, closeTo(1000, 0.5));
    expect(rects[0].top, closeTo(0, 0.5));
    expect(rects[7].bottom, closeTo(300, 0.5));
  });

  testWidgets('a tall pane gives tall pads', (tester) async {
    final rects = await pumpPads(tester, size: const Size(200, 400));
    for (final rect in rects) {
      expect(rect.width, closeTo(44, 0.5));
      expect(rect.height, closeTo(196, 0.5));
      expect(rect.height, greaterThan(rect.width));
    }
    expect(rects[4].top - rects[0].bottom, closeTo(8, 0.5));
    expect(rects[0].left, closeTo(0, 0.5));
    expect(rects[3].right, closeTo(200, 0.5));
    expect(rects[7].bottom, closeTo(400, 0.5));
  });

  testWidgets('a short pane keeps 24 px rows and scrolls to the second row', (
    tester,
  ) async {
    await pumpGrid(tester, size: const Size(400, 30));
    for (var i = 0; i < 4; i++) {
      final rect = tester.getRect(find.byKey(Key('pad-$i')));
      expect(rect.width, closeTo(94, 0.5));
      expect(rect.height, closeTo(24, 0.5));
    }

    final scrollable = gridScrollable(tester);
    expect(scrollable.position.maxScrollExtent, greaterThan(0));
    scrollable.position.jumpTo(scrollable.position.maxScrollExtent);
    await tester.pumpAndSettle();

    expect(
      tester.getRect(find.byKey(const Key('pad-7'))).bottom,
      lessThanOrEqualTo(30.5),
    );
  });

  testWidgets('a shared inset clears every edge', (tester) async {
    final rects = await pumpPads(tester, size: const Size(336, 120), inset: 8);

    // 336 - 2*8 = 320 usable across: four 74 px columns with 8 px gaps.
    // 120 - 2*8 = 104 usable down; minus the 8 px row gap, 48 px rows.
    for (final rect in rects) {
      expect(rect.width, closeTo(74, 0.5));
      expect(rect.height, closeTo(48, 0.5));
    }
    expect(rects[1].left - rects[0].right, closeTo(8, 0.5));
    expect(rects[0].left, closeTo(8, 0.5));
    expect(rects[3].right, closeTo(328, 0.5));
    expect(rects[4].top - rects[0].bottom, closeTo(8, 0.5));
    // 8 px clear above the first row and below the last; the roomy grid has no
    // scroll range.
    expect(rects[0].top, closeTo(8, 0.5));
    expect(rects[7].bottom, closeTo(112, 0.5));

    final scrollable = gridScrollable(tester);
    expect(scrollable.position.maxScrollExtent, closeTo(0, 0.01));
  });

  testWidgets('independent leading and trailing insets keep pad width', (
    tester,
  ) async {
    final rects = await pumpPads(
      tester,
      size: const Size(336, 120),
      inset: 8,
      leadingInset: 4,
      trailingInset: 12,
    );

    // 336 - 4 - 12 = 320 usable across: the same 74 px columns as 8 px sides.
    for (final rect in rects) {
      expect(rect.width, closeTo(74, 0.5));
      expect(rect.height, closeTo(48, 0.5));
    }
    expect(rects[0].left, closeTo(4, 0.5));
    expect(rects[3].right, closeTo(324, 0.5));
    expect(rects[0].top, closeTo(8, 0.5));
    expect(rects[7].bottom, closeTo(112, 0.5));
  });

  testWidgets('neighbouring pads share one face padding tier', (tester) async {
    for (final (size, inset, facePadding) in const [
      (Size(400, 200), 0.0, 8.0),
      (Size(197, 120), 8.0, 3.0),
      (Size(60, 200), 0.0, 0.0),
    ]) {
      await pumpGrid(
        tester,
        size: size,
        inset: inset,
        children: [
          for (var i = 0; i < 8; i++) PadFace(action: 'CUE', label: Text('$i')),
        ],
      );

      final paddings = [
        for (var i = 0; i < 4; i++)
          tester
              .widget<Padding>(
                find
                    .descendant(
                      of: find.byType(PadFace).at(i),
                      matching: find.byType(Padding),
                    )
                    .first,
              )
              .padding,
      ];
      expect(
        paddings,
        everyElement(EdgeInsets.all(facePadding)),
        reason: '$size',
      );
    }
  });

  testWidgets('neighbouring pads share header visibility', (tester) async {
    await pumpGrid(
      tester,
      size: const Size(87, 200),
      children: [
        for (var i = 0; i < 8; i++)
          PadFace(
            action: 'CUE',
            indicatorColor: const Color(0xFF112233),
            label: Text('$i'),
          ),
      ],
    );

    // 87 px splits into 22/22/22/21 px columns; the 21 px column leaves 15 px
    // after 3 px padding, below the 16 px header minimum, so all pads drop it.
    expect(find.text('CUE'), findsNothing);
  });

  testWidgets('an inset that leaves no width paints nothing', (tester) async {
    await pumpGrid(tester, size: const Size(12, 120), inset: 8);
    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('pad-0')), findsNothing);
  });

  testWidgets('an ultra-narrow pane shrinks gaps, never the pad count', (
    tester,
  ) async {
    for (final size in const [Size(80, 80), Size(120, 60), Size(28, 200)]) {
      final rects = await pumpPads(tester, size: size);
      expect(tester.takeException(), isNull, reason: '$size');
      for (final rect in rects) {
        expect(rect.width, greaterThan(0), reason: '$size');
        expect(rect.height, greaterThan(0), reason: '$size');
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
  });

  testWidgets('the gap shrinks before the pads leave 24 px', (tester) async {
    // 24 px pads need 96 px plus three gaps. 120 px keeps the full 8 px gap;
    // 104 px splits its 8 px slack into three equal 8/3 px gaps; 96 px has no
    // gap left.
    for (final (width, gap, padWidth) in const [
      (120.0, 8.0, 24.0),
      (104.0, 8 / 3, 24.0),
      (96.0, 0.0, 24.0),
    ]) {
      final rects = await pumpPads(tester, size: Size(width, 120));
      for (final rect in rects) {
        expect(rect.width, closeTo(padWidth, 0.01), reason: '$width');
      }
      for (var column = 0; column < 3; column++) {
        expect(
          rects[column + 1].left - rects[column].right,
          closeTo(gap, 0.01),
          reason: '$width',
        );
      }
      expect(rects[3].right, closeTo(width, 0.01), reason: '$width');
    }
  });

  testWidgets('gaps shrink before pads fall below their 24 px minimum', (
    tester,
  ) async {
    final rects = await pumpPads(tester, size: const Size(88, 120));
    expect(tester.takeException(), isNull);

    // 88 px cannot hold four 24 px columns plus gaps, so the gap gives way
    // entirely and the pads take 22 px each.
    for (final rect in rects) {
      expect(rect.width, closeTo(22, 0.5));
    }
    expect(rects[1].left - rects[0].right, closeTo(0, 0.01));
    expect(rects[3].right, closeTo(88, 0.5));
  });

  testWidgets('an extremely narrow pane still fits four columns', (
    tester,
  ) async {
    final rects = await pumpPads(tester, size: const Size(20, 200));
    expect(tester.takeException(), isNull);
    for (final rect in rects) {
      expect(rect.width, closeTo(5, 0.01));
    }
    expect(rects[1].left, closeTo(rects[0].right, 0.01));
    expect(rects[3].right, closeTo(20, 0.01));
  });

  testWidgets('a narrow short pane fits the width and scrolls the rows', (
    tester,
  ) async {
    await pumpGrid(tester, size: const Size(120, 30));
    expect(tester.takeException(), isNull);
    for (var i = 0; i < 4; i++) {
      final rect = tester.getRect(find.byKey(Key('pad-$i')));
      expect(rect.width, closeTo(24, 0.5));
      expect(rect.height, closeTo(24, 0.5));
    }
    expect(
      tester.getRect(find.byKey(const Key('pad-3'))).right,
      closeTo(120, 0.5),
    );

    final scrollable = gridScrollable(tester);
    expect(scrollable.position.maxScrollExtent, greaterThan(0));
    scrollable.position.jumpTo(scrollable.position.maxScrollExtent);
    await tester.pumpAndSettle();
    expect(
      tester.getRect(find.byKey(const Key('pad-7'))).bottom,
      lessThanOrEqualTo(30.5),
    );
  });

  testWidgets('a fractional pane keeps equal widths and 8 px gaps', (
    tester,
  ) async {
    final rects = await pumpPads(tester, size: const Size(290, 260));
    expect(tester.takeException(), isNull);
    // 290 px is four 66.5 px columns with three 8 px gaps.
    for (final rect in rects) {
      expect(rect.width, closeTo(66.5, 0.01));
      expect(rect.height, closeTo(126, 0.01));
    }
    expect(rects[0].left, closeTo(0, 0.01));
    expect(rects[1].left, closeTo(74.5, 0.01));
    expect(rects[2].left, closeTo(149, 0.01));
    expect(rects[3].left, closeTo(223.5, 0.01));
    expect(rects[3].right, closeTo(290, 0.01));
    expect(rects[4].top - rects[0].bottom, closeTo(8, 0.01));
    expect(rects[7].bottom, closeTo(260, 0.01));
  });

  testWidgets('pad and gap edges land on whole device pixels at 2x', (
    tester,
  ) async {
    const dpr = 2.0;
    final rects = await pumpPads(
      tester,
      size: const Size(290, 260),
      devicePixelRatio: dpr,
    );
    bool onPixel(double value) =>
        ((value * dpr) - (value * dpr).roundToDouble()).abs() < 1e-6;

    for (final rect in rects) {
      expect(onPixel(rect.left), isTrue, reason: 'left ${rect.left}');
      expect(onPixel(rect.right), isTrue, reason: 'right ${rect.right}');
      expect(onPixel(rect.top), isTrue, reason: 'top ${rect.top}');
      expect(onPixel(rect.bottom), isTrue, reason: 'bottom ${rect.bottom}');
    }
    // The column and row gap boundaries are pad edges as well, so this also
    // pins both gaps to whole device pixels.
    expect(rects[1].left, closeTo(74.5, 0.01));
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
