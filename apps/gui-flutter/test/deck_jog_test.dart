import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gui_flutter/core/theme/deck_accent.dart';
import 'package:gui_flutter/core/theme/material_theme.dart';
import 'package:gui_flutter/core/theme/mixar_accent.dart';
import 'package:gui_flutter/core/theme/mixar_palette.dart';
import 'package:gui_flutter/core/utils/jog_ticks.dart';
import 'package:gui_flutter/providers/mixer/engine_providers.dart';
import 'package:gui_flutter/widgets/mixer/deck_jog_host.dart';
import 'package:gui_flutter/widgets/mixer/jog_platter.dart';
import 'package:gui_flutter/widgets/shell/mixar_theme.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_engine_transport.dart';
import 'support/mixar_material_app.dart';

/// 1×1 opaque PNG — enough for the cover to hold real image bytes.
final _kTinyPngArtwork = Uint8List.fromList(const [
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, //
  0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
  0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x02, 0x00, 0x00, 0x00, 0x90, 0x77, 0x53,
  0xDE, 0x00, 0x00, 0x00, 0x0C, 0x49, 0x44, 0x41,
  0x54, 0x08, 0xD7, 0x63, 0xF8, 0xCF, 0xC0, 0x00,
  0x00, 0x03, 0x01, 0x01, 0x00, 0x18, 0xDD, 0x8D,
  0xB4, 0x00, 0x00, 0x00, 0x00, 0x49, 0x45, 0x4E,
  0x44, 0xAE, 0x42, 0x60, 0x82,
]);

/// The platter alone, with this file's defaults. Tests that need to re-pump
/// the platter from their own state build this inside their own builder.
Widget _platterFace({
  Uint8List? artwork,
  double? bpm = 120,
  bool enabled = true,
  bool jogTouching = false,
  bool hasTrack = true,
  DeckAccent accent = DeckAccent.a,
  int positionMs = 0,
  int? durationMs = 180_000,
  double side = 200,
}) {
  return SizedBox.square(
    dimension: side,
    child: JogPlatter(
      accent: accent,
      playing: false,
      hasTrack: hasTrack,
      bpm: bpm,
      enabled: enabled,
      jogTouching: jogTouching,
      artwork: artwork,
      positionMs: positionMs,
      durationMs: durationMs,
    ),
  );
}

/// A centred [body] under the app theme, so theme plumbing lives in one place.
Widget _app(Widget body, {MixarThemeData? theme}) {
  final resolved = theme ?? MixarThemeData.dark();
  return MaterialApp(
    theme: materialUiThemeFromMixar(resolved),
    builder: mixarMaterialAppBuilder(resolved),
    home: Scaffold(body: Center(child: body)),
  );
}

typedef _ArcCall = ({
  ui.Rect rect,
  double startAngle,
  double sweepAngle,
  ui.Paint paint,
});

class _RecordingCanvas implements ui.Canvas {
  final arcs = <_ArcCall>[];
  final circles = <(double, ui.Paint)>[];
  final lines = <(ui.Offset, ui.Offset, ui.Paint)>[];

  @override
  void drawArc(
    ui.Rect rect,
    double startAngle,
    double sweepAngle,
    bool useCenter,
    ui.Paint paint,
  ) {
    arcs.add((
      rect: rect,
      startAngle: startAngle,
      sweepAngle: sweepAngle,
      paint: paint,
    ));
  }

  @override
  void drawCircle(ui.Offset c, double radius, ui.Paint paint) {
    circles.add((radius, paint));
  }

  @override
  void drawLine(ui.Offset p1, ui.Offset p2, ui.Paint paint) {
    lines.add((p1, p2, paint));
  }

  @override
  void save() {}

  @override
  void restore() {}

  @override
  void translate(double dx, double dy) {}

  @override
  void scale(double sx, [double? sy]) {}

  @override
  void rotate(double radians) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

void main() {
  Future<void> pumpPlatter(
    WidgetTester tester, {
    required int positionMs,
    bool jogTouching = true,
  }) async {
    await tester.pumpWidget(
      _app(_platterFace(positionMs: positionMs, jogTouching: jogTouching)),
    );
  }

  for (final (side, localRadius) in [(200.0, 90.5), (400.0, 100.0)]) {
    testWidgets('jog platter at $side px paints at local radius $localRadius', (
      tester,
    ) async {
      await tester.pumpWidget(_app(_platterFace(side: side)));
      final plate = find.byKey(const ValueKey('jog-plate'));
      expect(plate, paints..circle(radius: localRadius));
    });
  }

  testWidgets('jog ring has 48 ticks, 5° wide, 2.5° gaps, 10% thick', (
    tester,
  ) async {
    await tester.pumpWidget(_app(_platterFace(side: 200, positionMs: 90_000)));
    final theme = MixarThemeData.dark();
    final plate = tester.widget<CustomPaint>(
      find.byKey(const ValueKey('jog-plate')),
    );
    final canvas = _RecordingCanvas();
    plate.painter!.paint(
      canvas,
      tester.getSize(find.byKey(const ValueKey('jog-plate'))),
    );

    expect(canvas.arcs.length, kJogTickCount);
    expect(kJogTickCount, 48);
    expect(kJogTickSweepDeg, 5);
    expect(kJogTickGapDeg, 2.5);
    expect(
      kJogTickCount * (kJogTickSweepDeg + kJogTickGapDeg),
      closeTo(360, 1e-9),
    );
    expect(kJogTickThicknessFraction, 0.1);

    final sweep = kJogTickSweepDeg * math.pi / 180;
    final gap = kJogTickGapDeg * math.pi / 180;
    for (var i = 0; i < canvas.arcs.length; i++) {
      final arc = canvas.arcs[i];
      expect(arc.sweepAngle, closeTo(sweep, 1e-6));
      final next = canvas.arcs[(i + 1) % canvas.arcs.length];
      final nextStart = i == canvas.arcs.length - 1
          ? next.startAngle + 2 * math.pi
          : next.startAngle;
      expect(nextStart - (arc.startAngle + arc.sweepAngle), closeTo(gap, 1e-6));
      final outerRadius = arc.rect.width / 2 + arc.paint.strokeWidth / 2;
      expect(arc.paint.strokeWidth, closeTo(outerRadius * 0.10, 0.01));
    }

    final elapsed = canvas.arcs
        .where(
          (a) => a.paint.color.toARGB32() == theme.colors.foreground.toARGB32(),
        )
        .length;
    final rest = canvas.arcs
        .where((a) => a.paint.color.toARGB32() == MixarZinc.s700.toARGB32())
        .length;
    expect(elapsed, 24);
    expect(rest, 24);
  });

  testWidgets('jog plate, ring and marker follow light and dark tokens', (
    tester,
  ) async {
    for (final brightness in Brightness.values) {
      for (final palette in MixarAccentPalette.values) {
        final theme = MixarThemeData.of(palette, brightness);
        await tester.pumpWidget(
          _app(_platterFace(side: 200, positionMs: 30_000), theme: theme),
        );
        final plate = tester.widget<CustomPaint>(
          find.byKey(const ValueKey('jog-plate')),
        );
        final marker = tester.widget<CustomPaint>(
          find.byKey(const ValueKey('jog-marker-layer')),
        );
        final dynamic platePainter = plate.painter;
        final dynamic markerPainter = marker.painter;
        expect(platePainter.plate, theme.colors.background);
        expect(platePainter.outline, theme.colors.border);
        expect(platePainter.elapsed, theme.colors.foreground);
        expect(
          platePainter.rest,
          brightness == Brightness.light ? MixarZinc.s300 : MixarZinc.s700,
        );
        expect(markerPainter.spindle, theme.colors.background);
        expect(markerPainter.marker, theme.colors.foreground);
        expect(markerPainter.markerOutline, theme.colors.background);
      }
    }
  });

  testWidgets('jog uses no deck colour for any deck accent', (tester) async {
    final theme = MixarThemeData.dark();
    for (final accent in DeckAccent.values) {
      await tester.pumpWidget(
        _app(_platterFace(accent: accent, jogTouching: true), theme: theme),
      );
      final plate = tester.widget<CustomPaint>(
        find.byKey(const ValueKey('jog-plate')),
      );
      final marker = tester.widget<CustomPaint>(
        find.byKey(const ValueKey('jog-marker-layer')),
      );
      final dynamic platePainter = plate.painter;
      final dynamic markerPainter = marker.painter;
      final deckAccentColor = deckInk(accent, theme.colors.brightness);
      final colors = <Color>[
        platePainter.plate as Color,
        platePainter.outline as Color,
        platePainter.elapsed as Color,
        platePainter.rest as Color,
        markerPainter.spindle as Color,
        markerPainter.marker as Color,
        markerPainter.markerOutline as Color,
      ];
      for (final color in colors) {
        expect(color.toARGB32(), isNot(deckAccentColor.toARGB32()));
      }
      // Touched outline is the foreground token.
      expect(platePainter.outline, theme.colors.foreground);
    }
  });

  testWidgets('jog cover is 78% of the plate diameter and matches tokens', (
    tester,
  ) async {
    expect(kJogCoverDiameterFraction, 0.78);
    await tester.pumpWidget(
      _app(_platterFace(side: 200, artwork: _kTinyPngArtwork)),
    );
    final plateRect = tester.getRect(find.byKey(const ValueKey('jog-plate')));
    final coverRect = tester.getRect(find.byKey(const ValueKey('jog-cover')));
    expect(coverRect.width, closeTo(plateRect.shortestSide * 0.78, 0.5));
    expect(coverRect.height, closeTo(plateRect.shortestSide * 0.78, 0.5));
  });

  testWidgets('JogPlatter follows playhead on vinyl timebase while touching', (
    tester,
  ) async {
    // One-eighth of a vinyl revolution → +45°.
    final movedMs = (vinylRevolutionMs() / 8).round();

    await pumpPlatter(tester, positionMs: 0);
    await tester.pump();
    final startRot = debugReadJogPlatterRotation(
      tester.state(find.byType(JogPlatter)),
    );

    await pumpPlatter(tester, positionMs: movedMs);
    await tester.pump();
    final endRot = debugReadJogPlatterRotation(
      tester.state(find.byType(JogPlatter)),
    );

    expect(
      endRot - startRot,
      closeTo(45, 1),
      reason:
          'hardware touch must rotate one visual rev per vinyl rev of music',
    );
  });

  testWidgets('JogPlatter completes a full turn for one vinyl revolution', (
    tester,
  ) async {
    await pumpPlatter(tester, positionMs: 0);
    await tester.pump();
    final startRot = debugReadJogPlatterRotation(
      tester.state(find.byType(JogPlatter)),
    );

    await pumpPlatter(tester, positionMs: vinylRevolutionMs().round());
    await tester.pump();
    final endRot = debugReadJogPlatterRotation(
      tester.state(find.byType(JogPlatter)),
    );

    expect(endRot - startRot, closeTo(360, 1));
  });

  testWidgets('local drag freezes playhead-driven rotation', (tester) async {
    var positionMs = 0;
    late StateSetter setPos;
    await tester.pumpWidget(
      _app(
        StatefulBuilder(
          builder: (context, setState) {
            setPos = setState;
            // Rebuild the platter from this state, so the position jump really
            // reaches the widget.
            return _platterFace(positionMs: positionMs);
          },
        ),
      ),
    );
    await tester.pump();

    final state = tester.state(find.byType(JogPlatter));
    debugSetJogPlatterDragging(state, dragging: true);
    expect(debugReadJogPlatterDragging(state), isTrue);
    final duringDrag = debugReadJogPlatterRotation(state);

    // Playhead jumps a full vinyl rev; active drag must keep the local angle.
    setPos(() => positionMs = vinylRevolutionMs().round());
    await tester.pump();
    final stateAfter = tester.state(find.byType(JogPlatter));
    expect(
      identical(state, stateAfter),
      isTrue,
      reason: 'JogPlatter State must be preserved across position updates',
    );
    expect(debugReadJogPlatterDragging(stateAfter), isTrue);
    final afterPlayhead = debugReadJogPlatterRotation(stateAfter);

    expect(
      afterPlayhead,
      closeTo(duringDrag, 1),
      reason: 'local drag must freeze playhead sync',
    );
  });

  testWidgets('hiding a held platter releases jog touch after teardown', (
    tester,
  ) async {
    final engine = FakeEngineTransport();
    final active = ValueNotifier<bool>(true);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          engineTransportProvider.overrideWith((ref) async => engine),
          deckTrackIdProvider.overrideWith((ref, deckId) => 'track-1'),
        ],
        child: _app(
          ValueListenableBuilder<bool>(
            valueListenable: active,
            builder: (context, isActive, _) => SizedBox.square(
              dimension: 200,
              child: DeckJogHost(
                deckId: 0,
                hasTrack: true,
                accent: DeckAccent.a,
                active: isActive,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    final gesture = await tester.startGesture(
      tester.getCenter(find.byType(JogPlatter)),
    );
    await tester.pump();
    expect(engine.jogTouches, [(0, true)]);

    active.value = false;
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(engine.jogTouches, [(0, true), (0, false)]);
    await gesture.up();
    await tester.pump();
  });

  testWidgets('the cover shows artwork or falls back to the plain disc', (
    tester,
  ) async {
    Future<void> pumpWithArtwork(Uint8List? artwork) async {
      await tester.pumpWidget(_app(_platterFace(artwork: artwork)));
      await tester.pump();
    }

    await pumpWithArtwork(_kTinyPngArtwork);
    expect(
      find.byType(Image),
      findsOneWidget,
      reason: 'a loaded deck puts its cover art on the turning cover',
    );
    expect(find.byKey(const ValueKey('jog-cover-rotation')), findsOneWidget);

    await pumpWithArtwork(null);
    expect(
      find.byType(Image),
      findsNothing,
      reason: 'without artwork the cover falls back to a plain disc',
    );
    expect(find.byKey(const ValueKey('jog-cover-plain')), findsOneWidget);

    await pumpWithArtwork(Uint8List(0));
    expect(
      find.byType(Image),
      findsNothing,
      reason: 'empty artwork bytes must not reach the decoder',
    );
  });
  testWidgets('empty deck paints the spindle but no foreground jog marker', (
    tester,
  ) async {
    await tester.pumpWidget(_app(_platterFace(hasTrack: false)));
    final emptyMarker = tester.widget<CustomPaint>(
      find.byKey(const ValueKey('jog-marker-layer')),
    );
    final emptyCanvas = _RecordingCanvas();
    emptyMarker.painter!.paint(
      emptyCanvas,
      tester.getSize(find.byKey(const ValueKey('jog-marker-layer'))),
    );
    expect(emptyCanvas.circles, hasLength(1), reason: 'plain disc spindle');
    expect(emptyCanvas.lines, isEmpty, reason: 'no marker on an empty deck');

    await tester.pumpWidget(_app(_platterFace()));
    final loadedMarker = tester.widget<CustomPaint>(
      find.byKey(const ValueKey('jog-marker-layer')),
    );
    final loadedCanvas = _RecordingCanvas();
    loadedMarker.painter!.paint(
      loadedCanvas,
      tester.getSize(find.byKey(const ValueKey('jog-marker-layer'))),
    );
    expect(loadedCanvas.circles, hasLength(1));
    expect(loadedCanvas.lines, hasLength(2));
  });
}
