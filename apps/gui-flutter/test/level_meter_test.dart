import 'package:flutter_test/flutter_test.dart';
import 'package:gui_flutter/core/theme/material_theme.dart';
import 'package:gui_flutter/widgets/mixer/level_meter.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:material_ui/material_ui.dart';

import 'support/mixar_material_app.dart';

void main() {
  test('vertical meter is 12 segments, 5px every 6px', () {
    expect(kLevelMeterSegments, 12);
    expect(kLevelMeterSegmentHeight, 5);
    expect(kLevelMeterSegmentGap, 1);
    expect(kLevelMeterHeight, 71);
  });

  test('segmentOn lights from bottom by threshold', () {
    expect(segmentOn(0, 0), isFalse);
    expect(segmentOn(1 / 12, 0), isTrue);
    expect(segmentOn(0.5, 5), isTrue);
    expect(segmentOn(0.5, 6), isFalse);
  });

  test('holdSegment ignores sub-threshold residual', () {
    expect(holdSegment(0), isNull);
    expect(holdSegment(1e-5), isNull);
    expect(holdSegment(1 / 12), 0);
    expect(holdSegment(1), 11);
  });

  testWidgets('mono one ladder; stereo two; zeros use muted', (tester) async {
    final theme = MixarThemeData.dark();

    await tester.pumpWidget(
      MaterialApp(
        theme: materialUiThemeFromMixar(theme),
        builder: mixarMaterialAppBuilder(theme),
        home: const Scaffold(
          body: SizedBox(
            height: 200,
            child: Row(
              children: [
                SizedBox(
                  width: 8,
                  height: kLevelMeterHeight,
                  child: LevelMeter(
                    levels: zeroDeckLevels,
                    mode: LevelMeterMode.mono,
                  ),
                ),
                SizedBox(
                  width: 11,
                  height: kLevelMeterHeight,
                  child: LevelMeter(
                    levels: zeroDeckLevels,
                    mode: LevelMeterMode.stereo,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    expect(find.byType(LevelMeter), findsNWidgets(2));
    // mono: one ladder; stereo: two ladders, each drawn by one painter.
    final ladders = find.descendant(
      of: find.byType(LevelMeter),
      matching: find.byType(CustomPaint),
    );
    expect(ladders, findsNWidgets(3));

    final boxes = tester.renderObjectList<RenderBox>(ladders);
    expect(boxes.map((b) => b.size).toList(), const [
      Size(8, kLevelMeterHeight),
      Size(5, kLevelMeterHeight),
      Size(5, kLevelMeterHeight),
    ]);

    for (var i = 0; i < 3; i++) {
      expect(ladders.at(i), paints..rrect(color: theme.colors.muted));
    }
  });

  testWidgets('horizontal mono 12 / stereo 24; segment height >= 6', (
    tester,
  ) async {
    final theme = MixarThemeData.dark();

    await tester.pumpWidget(
      MaterialApp(
        theme: materialUiThemeFromMixar(theme),
        builder: mixarMaterialAppBuilder(theme),
        home: const Scaffold(
          body: SizedBox(
            width: 200,
            child: Column(
              children: [
                SizedBox(
                  height: 6,
                  child: LevelMeter(
                    levels: zeroDeckLevels,
                    mode: LevelMeterMode.mono,
                    orientation: LevelMeterOrientation.horizontal,
                  ),
                ),
                SizedBox(
                  height: 13,
                  child: LevelMeter(
                    levels: zeroDeckLevels,
                    mode: LevelMeterMode.stereo,
                    orientation: LevelMeterOrientation.horizontal,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    expect(find.byType(LevelMeter), findsNWidgets(2));
    // mono: one ladder; stereo: two ladders, each drawn by one painter.
    final ladders = find.descendant(
      of: find.byType(LevelMeter),
      matching: find.byType(CustomPaint),
    );
    expect(ladders, findsNWidgets(3));

    final boxes = tester.renderObjectList<RenderBox>(ladders);
    expect(boxes.every((b) => b.size.height >= 6), isTrue);
    expect(boxes.every((b) => b.size.width > 0), isTrue);
    for (var i = 0; i < 3; i++) {
      expect(ladders.at(i), paints..rrect(color: theme.colors.muted));
    }
  });
}
