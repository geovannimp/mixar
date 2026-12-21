import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:gui_flutter/core/utils/waveform_beat_grid.dart';
import 'package:gui_flutter/core/utils/waveform_overlay_geometry.dart';
import 'package:gui_flutter/core/utils/waveform_section_painter.dart';
import 'package:gui_flutter/src/rust/api/library.dart' show BeatGridSegmentData;

import 'support/waveform_grid_pixels.dart';

void main() {
  test('paintBeatGrid paints arrows on both lane edges', () async {
    const width = 120;
    final bytes = await beatGridPixels(
      marks: const [],
      phaseArrows: const [60],
      size: const Size(120, 40),
    );
    int alphaAt(int x, int y) => bytes.getUint8((y * width + x) * 4 + 3);

    // Top and bottom triangles converge on the arrow column.
    expect(alphaAt(60, 1), greaterThan(0));
    expect(alphaAt(60, 39), greaterThan(0));
    // The bar line runs between them.
    expect(alphaAt(60, 20), greaterThan(0));
    // Neighbouring columns stay clean.
    expect(alphaAt(19, 20), 0);
    expect(alphaAt(61, 20), 0);
    expect(alphaAt(20, 1), 0);
    expect(alphaAt(20, 39), 0);
  });

  test('paintBeatGrid marks stay one logical pixel wide', () async {
    const width = 200;
    const height = 40;
    final bytes = await beatGridPixels(marks: beatGridSampleMarks);
    int alphaAt(int x, int y) => bytes.getUint8((y * width + x) * 4 + 3);
    const midY = height ~/ 2;

    for (final x in [20, 60]) {
      expect(alphaAt(x, midY), greaterThan(0));
      expect(
        alphaAt(x - 1, midY),
        0,
        reason: 'bar/beat mark at $x leaked into the left neighbour',
      );
      expect(
        alphaAt(x + 1, midY),
        0,
        reason: 'bar/beat mark at $x leaked into the right neighbour',
      );
    }
  });

  test(
    'paintBeatGrid phase arrows keep the 128 px triangle geometry',
    () async {
      const width = 120;
      const height = 128;
      final bytes = await beatGridPixels(
        marks: const [],
        phaseArrows: const [60],
        size: const Size(120, 128),
      );
      int alphaAt(int x, int y) => bytes.getUint8((y * width + x) * 4 + 3);

      // The arrow's own bar line stays one logical pixel wide between the two
      // triangles.
      expect(alphaAt(60, 64), greaterThan(0));
      expect(alphaAt(59, 64), 0);
      expect(alphaAt(61, 64), 0);

      // The top triangle spans x 55..65 on its base row and tapers to a tip
      // 8 px below the top edge.
      expect(alphaAt(54, 0), 0);
      expect(alphaAt(55, 0), greaterThan(0));
      expect(alphaAt(64, 0), greaterThan(0));
      expect(alphaAt(65, 0), 0);
      expect(alphaAt(59, 7), greaterThan(0));
      expect(alphaAt(59, 8), 0);

      // The bottom triangle mirrors it from the bottom edge.
      expect(alphaAt(54, height - 1), 0);
      expect(alphaAt(55, height - 1), greaterThan(0));
      expect(alphaAt(64, height - 1), greaterThan(0));
      expect(alphaAt(65, height - 1), 0);
      expect(alphaAt(59, height - 8), greaterThan(0));
      expect(alphaAt(59, height - 9), 0);
    },
  );

  test('msToX maps mid-window to half width', () {
    expect(
      msToX(ms: 30_000, originMs: 0, spanMs: 60_000, width: 200),
      closeTo(100, 1e-6),
    );
  });

  test('msToX is origin relative', () {
    expect(
      msToX(ms: 15_000, originMs: 10_000, spanMs: 10_000, width: 200),
      closeTo(100, 1e-6),
    );
  });

  test('msToX clamps and rejects invalid span', () {
    expect(msToX(ms: -10, originMs: 0, spanMs: 1000, width: 100), 0);
    expect(msToX(ms: 2000, originMs: 0, spanMs: 1000, width: 100), 100);
    expect(msToX(ms: 500, originMs: 0, spanMs: 0, width: 100), 0);
  });

  test('loopRegionRect is null when out <= in or span invalid', () {
    expect(
      loopRegionRect(
        inMs: 10,
        outMs: 10,
        originMs: 0,
        spanMs: 1000,
        width: 100,
        height: 40,
      ),
      isNull,
    );
    expect(
      loopRegionRect(
        inMs: 0,
        outMs: 100,
        originMs: 0,
        spanMs: 0,
        width: 100,
        height: 40,
      ),
      isNull,
    );
  });

  test('loopRegionRect spans the loop as a full-height rect', () {
    final r = loopRegionRect(
      inMs: 25_000,
      outMs: 50_000,
      originMs: 0,
      spanMs: 100_000,
      width: 200,
      height: 40,
    )!;
    expect(r.left, closeTo(50, 1e-6));
    expect(r.width, closeTo(50, 1e-6));
    expect(r.top, 0);
    expect(r.bottom, 40);
  });

  test('loopRegionRect follows a zoomed window', () {
    final r = loopRegionRect(
      inMs: 30_000,
      outMs: 40_000,
      originMs: 20_000,
      spanMs: 40_000,
      width: 200,
      height: 40,
    )!;
    expect(r.left, closeTo(50, 1e-6));
    expect(r.width, closeTo(50, 1e-6));
  });

  test(
    'paintBeatGrid keeps neutral, bar-stronger colours by default',
    () async {
      final sample = await sampleBeatGridColours();
      expect(sample.barAlpha, greaterThan(sample.beatAlpha));
      expect(sample.barRgb.$1, lessThan(sample.barRgb.$2));
      expect(
        sample.barRgb.$2,
        lessThan(sample.barRgb.$3),
        reason: 'neutral grey is cool',
      );
    },
  );

  test('paintBeatGrid uses the edit accent and keeps bars heavier', () async {
    final sample = await sampleBeatGridColours(
      editAccent: const Color(0xFF00FF00),
    );
    expect(sample.barAlpha, greaterThan(sample.beatAlpha));
    expect(sample.beatAlpha, greaterThan(0));
    expect(sample.barRgb.$2, greaterThan(sample.barRgb.$1));
    expect(sample.barRgb.$2, greaterThan(sample.barRgb.$3));
  });

  test('edit accent never moves the marks of a segmented grid', () async {
    const width = 200;
    const height = 40;
    final marks = beatGridXs(
      segments: const [
        BeatGridSegmentData(
          startTimeMs: 0,
          bpm: 120,
          beatsPerBar: 4,
          beatUnit: 4,
          startBeatIndex: 0,
          downbeatOffsetBeats: 0,
        ),
        BeatGridSegmentData(
          startTimeMs: 30000,
          bpm: 100,
          beatsPerBar: 4,
          beatUnit: 4,
          startBeatIndex: 60,
          downbeatOffsetBeats: 1,
        ),
      ],
      originMs: 0,
      spanMs: 60000,
      width: width.toDouble(),
    );
    expect(marks, isNotEmpty);
    final neutral = await beatGridPixels(marks: marks);
    final accented = await beatGridPixels(
      marks: marks,
      editAccent: const Color(0xFFFF0000),
    );
    expect(
      paintedColumns(neutral, width, height),
      paintedColumns(accented, width, height),
    );
  });

  test('paintBeatGrid forwards the edit accent', () async {
    const size = Size(40, 20);
    const marks = [BeatMark(x: 20, isBar: true)];

    Future<(int, int, int)> sampleBar(Color? editAccent) async {
      final bytes = await beatGridPixels(
        marks: marks,
        size: size,
        editAccent: editAccent,
      );
      final column = strongestColumn(bytes, 40, x: 20, y: 10);
      return rgbAt(bytes, 40, column.column, 10);
    }

    final neutral = await sampleBar(null);
    final rgb = await sampleBar(const Color(0xFF0000FF));
    // The neutral grid is a cool grey, so it already has blue as its largest
    // channel. Comparing against the neutral raster proves the accent replaced
    // that grey instead of leaving it in place.
    expect(rgb.$3, greaterThan(rgb.$1));
    expect(rgb.$3, greaterThan(rgb.$2));
    expect(
      rgb.$1,
      lessThan(neutral.$1),
      reason: 'pure blue must clear the neutral grey red channel',
    );
  });

  test('WaveformSectionPainter paints cue and loop sections', () {
    final recorder = PictureRecorder();
    final canvas = Canvas(recorder);
    const painter = WaveformSectionPainter(
      sections: [
        WaveformSection(
          type: WaveformSectionType.cue,
          startMs: 1000,
          color: Color(0xFFFF0000),
          label: '1',
        ),
        WaveformSection(
          type: WaveformSectionType.loop,
          startMs: 2000,
          endMs: 4000,
          color: Color(0xFF00FF00),
        ),
      ],
      originMs: 0,
      spanMs: 10000,
      compact: false,
    );
    painter.paint(canvas, const Size(200, 40));
    recorder.endRecording().dispose();
  });
}
