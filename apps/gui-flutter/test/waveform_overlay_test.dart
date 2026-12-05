import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:gui_flutter/core/utils/waveform_beat_grid.dart';
import 'package:gui_flutter/core/utils/waveform_overlay_geometry.dart';
import 'package:gui_flutter/core/utils/waveform_overlay_pictures.dart';
import 'package:gui_flutter/core/utils/waveform_section_painter.dart';
import 'package:gui_flutter/src/rust/api/library.dart' show BeatGridSegmentData;

void main() {
  test('paintBeatGrid paints arrows on both lane edges', () async {
    const size = Size(120, 40);
    final recorder = PictureRecorder();
    paintBeatGrid(
      Canvas(recorder),
      marks: const [],
      phaseArrows: const [60],
      size: size,
    );
    final picture = recorder.endRecording();
    final image = await picture.toImage(120, 40);
    final bytes = await image.toByteData();
    int alphaAt(int x, int y) => bytes!.getUint8((y * 120 + x) * 4 + 3);

    // Top and bottom triangles converge on the arrow column.
    expect(alphaAt(60, 1), greaterThan(0));
    expect(alphaAt(60, 39), greaterThan(0));
    // The bar line runs between them.
    expect(alphaAt(60, 20), greaterThan(0));
    // Neighbouring columns stay clean.
    expect(alphaAt(20, 1), 0);
    expect(alphaAt(20, 39), 0);
    picture.dispose();
    image.dispose();
  });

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
      const width = 200;
      const height = 40;
      final bytes = await _gridPixels(
        marks: const [
          BeatMark(x: 20, isBar: true),
          BeatMark(x: 60, isBar: false),
        ],
      );
      final bar = _strongestColumn(bytes, width, x: 20, y: height ~/ 2);
      final beat = _strongestColumn(bytes, width, x: 60, y: height ~/ 2);
      expect(bar.alpha, greaterThan(beat.alpha));
      final barRgb = _rgbAt(bytes, width, bar.column, height ~/ 2);
      expect(barRgb.$1, lessThan(barRgb.$2));
      expect(barRgb.$2, lessThan(barRgb.$3), reason: 'neutral grey is cool');
    },
  );

  test('paintBeatGrid uses the edit accent and keeps bars heavier', () async {
    const width = 200;
    const height = 40;
    final bytes = await _gridPixels(
      marks: const [
        BeatMark(x: 20, isBar: true),
        BeatMark(x: 60, isBar: false),
      ],
      editAccent: const Color(0xFF00FF00),
    );
    final bar = _strongestColumn(bytes, width, x: 20, y: height ~/ 2);
    final beat = _strongestColumn(bytes, width, x: 60, y: height ~/ 2);
    expect(bar.alpha, greaterThan(beat.alpha));
    expect(beat.alpha, greaterThan(0));
    final barRgb = _rgbAt(bytes, width, bar.column, height ~/ 2);
    expect(barRgb.$2, greaterThan(barRgb.$1));
    expect(barRgb.$2, greaterThan(barRgb.$3));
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
    final neutral = await _gridPixels(marks: marks);
    final accented = await _gridPixels(
      marks: marks,
      editAccent: const Color(0xFFFF0000),
    );
    expect(
      _paintedColumns(neutral, width, height),
      _paintedColumns(accented, width, height),
    );
  });

  test('recordBeatGridPicture forwards the edit accent', () async {
    final picture = recordBeatGridPicture(
      marks: const [BeatMark(x: 20, isBar: true)],
      size: const Size(40, 20),
      editAccent: const Color(0xFF0000FF),
    );
    final image = await picture.toImage(40, 20);
    final bytes = (await image.toByteData())!;
    final column = _strongestColumn(bytes, 40, x: 20, y: 10);
    final rgb = _rgbAt(bytes, 40, column.column, 10);
    expect(rgb.$3, greaterThan(rgb.$1));
    expect(rgb.$3, greaterThan(rgb.$2));
    picture.dispose();
    image.dispose();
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

/// Rasterises one beat-grid picture so a test can read its painted pixels.
Future<ByteData> _gridPixels({
  required List<BeatMark> marks,
  Color? editAccent,
  Size size = const Size(200, 40),
}) async {
  final recorder = PictureRecorder();
  paintBeatGrid(
    Canvas(recorder),
    marks: marks,
    size: size,
    editAccent: editAccent,
  );
  final picture = recorder.endRecording();
  final image = await picture.toImage(size.width.toInt(), size.height.toInt());
  final bytes = (await image.toByteData())!;
  picture.dispose();
  image.dispose();
  return bytes;
}

int _alphaAt(ByteData bytes, int width, int x, int y) =>
    bytes.getUint8((y * width + x) * 4 + 3);

/// The strongest alpha in a one-pixel neighbourhood and the column it is on.
///
/// `drawLine` at a snapped x may land on either neighbouring device pixel, so a
/// sample must tolerate that without letting a neighbour's mark win.
({int alpha, int column}) _strongestColumn(
  ByteData bytes,
  int width, {
  required int x,
  required int y,
}) {
  var best = (alpha: 0, column: x);
  for (var column = x - 1; column <= x + 1; column++) {
    final alpha = _alphaAt(bytes, width, column, y);
    if (alpha > best.alpha) {
      best = (alpha: alpha, column: column);
    }
  }
  return best;
}

(int, int, int) _rgbAt(ByteData bytes, int width, int x, int y) {
  final i = (y * width + x) * 4;
  return (bytes.getUint8(i), bytes.getUint8(i + 1), bytes.getUint8(i + 2));
}

bool _columnPainted(ByteData bytes, int width, int height, int x) {
  for (var y = 0; y < height; y++) {
    if (_alphaAt(bytes, width, x, y) > 0) {
      return true;
    }
  }
  return false;
}

/// Every column carrying any mark. The grid has no phase arrows here, so the
/// set is exactly the rounded mark positions.
List<int> _paintedColumns(ByteData bytes, int width, int height) => [
  for (var x = 0; x < width; x++)
    if (_columnPainted(bytes, width, height, x)) x,
];
