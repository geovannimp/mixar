import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gui_flutter/core/utils/waveform_beat_grid.dart';
import 'package:gui_flutter/core/utils/waveform_layout.dart';
import 'package:gui_flutter/core/utils/waveform_overlay_pictures.dart';

/// The strip span shared by the waveform tests that read the grid pixels.
const gridStripSpanMs = 100000;

/// The grid layer spans two visible spans either side of the strip.
const gridWindowOriginMs = -2 * kWaveformVisibleMs;
const gridWindowSpanMs = gridStripSpanMs + 4 * kWaveformVisibleMs;

/// The bar/beat pair the beat-grid colour tests rasterise: the first downbeat
/// and the beat after it in the 120 BPM fixture used by the waveform tests.
const beatGridSampleMarks = [
  BeatMark(x: 20, isBar: true),
  BeatMark(x: 60, isBar: false),
];

/// One sampled beat-grid picture: the bar/beat weights and the columns carrying
/// any mark.
class GridSample {
  new({
    required this.barAlpha,
    required this.beatAlpha,
    required this.barRgb,
    required this.paintedColumns,
    required this.width,
  });

  final int barAlpha;
  final int beatAlpha;
  final (int, int, int) barRgb;
  final List<int> paintedColumns;
  final int width;
}

/// The bar and beat colours read back from one rasterised beat-grid picture.
class BeatGridColourSample {
  new({required this.barAlpha, required this.beatAlpha, required this.barRgb});

  final int barAlpha;
  final int beatAlpha;
  final (int, int, int) barRgb;
}

/// The grid painter inside [within], if that lane is showing a grid.
Finder gridPaintFinder({Finder? within}) {
  final finder = find.byWidgetPredicate(
    (w) =>
        w is CustomPaint &&
        w.painter.runtimeType.toString() == '_BeatGridPainter',
  );
  return within == null
      ? finder
      : find.descendant(of: within, matching: finder);
}

/// Source time → column in the strip-wide grid layer of [width].
int gridColumnFor(int sourceMs, int width) =>
    ((sourceMs - gridWindowOriginMs) / gridWindowSpanMs * width).round();

/// Copies [image]'s raw RGBA bytes and disposes it.
///
/// The image is disposed even when the pixel copy throws; callers decide what
/// a null result means.
Future<ByteData?> _imageBytes(ui.Image image) async {
  try {
    return await image.toByteData();
  } finally {
    image.dispose();
  }
}

/// Rasterises [picture] at [size] and returns its raw RGBA bytes.
///
/// Both the picture and the intermediate image are disposed even when the
/// pixel copy throws or returns nothing.
Future<ByteData> rasterizePicture(ui.Picture picture, ui.Size size) async {
  try {
    final image = await picture.toImage(
      size.width.toInt(),
      size.height.toInt(),
    );
    final bytes = await _imageBytes(image);
    if (bytes == null) {
      throw StateError('toByteData returned no pixels for $size');
    }
    return bytes;
  } finally {
    picture.dispose();
  }
}

/// Records and rasterises one beat-grid layer so a test can read its pixels.
Future<ByteData> beatGridPixels({
  required List<BeatMark> marks,
  List<double> phaseArrows = const [],
  Color? editAccent,
  Size size = const Size(200, 40),
}) {
  final recorder = ui.PictureRecorder();
  paintBeatGrid(
    ui.Canvas(recorder),
    marks: marks,
    phaseArrows: phaseArrows,
    editAccent: editAccent,
    size: size,
  );
  return rasterizePicture(recorder.endRecording(), size);
}

/// Rasterises [beatGridSampleMarks] and samples the bar and beat colours.
///
/// The two colour tests differ only in [editAccent], so they share this setup.
Future<BeatGridColourSample> sampleBeatGridColours({
  Color? editAccent,
  Size size = const Size(200, 40),
}) async {
  final width = size.width.toInt();
  final height = size.height.toInt();
  final bytes = await beatGridPixels(
    marks: beatGridSampleMarks,
    editAccent: editAccent,
    size: size,
  );
  final bar = strongestColumn(bytes, width, x: 20, y: height ~/ 2);
  final beat = strongestColumn(bytes, width, x: 60, y: height ~/ 2);
  return BeatGridColourSample(
    barAlpha: bar.alpha,
    beatAlpha: beat.alpha,
    barRgb: rgbAt(bytes, width, bar.column, height ~/ 2),
  );
}

/// Rasterises the grid layer a lane is currently painting and reads its bar,
/// beat and mark pixels.
///
/// [barSourceMs] and [beatSourceMs] default to the first downbeat and the beat
/// after it in the 120 BPM fixture used by the waveform tests.
Future<GridSample?> sampleGrid(
  WidgetTester tester, {
  Finder? within,
  int barSourceMs = 0,
  int beatSourceMs = 500,
}) async {
  final finder = gridPaintFinder(within: within);
  if (finder.evaluate().isEmpty) {
    return null;
  }
  final paint = tester.widget<CustomPaint>(finder);
  final painter = paint.painter;
  if (painter == null) {
    return null;
  }
  final size = tester.getSize(finder);
  final width = size.width.round();
  final height = size.height.round();
  final bytes = await tester.runAsync(() async {
    final recorder = ui.PictureRecorder();
    painter.paint(ui.Canvas(recorder), size);
    final picture = recorder.endRecording();
    try {
      final image = await picture.toImage(width, height);
      return await _imageBytes(image);
    } finally {
      picture.dispose();
    }
  });
  if (bytes == null) {
    return null;
  }
  final y = height ~/ 2;
  final bar = strongestColumn(
    bytes,
    width,
    x: gridColumnFor(barSourceMs, width),
    y: y,
  );
  final beat = strongestColumn(
    bytes,
    width,
    x: gridColumnFor(beatSourceMs, width),
    y: y,
  );
  return GridSample(
    barAlpha: bar.alpha,
    beatAlpha: beat.alpha,
    barRgb: rgbAt(bytes, width, bar.column, y),
    paintedColumns: paintedColumns(bytes, width, height),
    width: width,
  );
}

int _alphaAt(ByteData bytes, int width, int x, int y) =>
    bytes.getUint8((y * width + x) * 4 + 3);

/// The strongest alpha in a one-pixel neighbourhood and the column it is on.
///
/// `drawLine` at a snapped x may land on either neighbouring device pixel, so a
/// sample must tolerate that without letting a neighbour's mark win.
({int alpha, int column}) strongestColumn(
  ByteData bytes,
  int width, {
  required int x,
  required int y,
}) {
  var best = (alpha: 0, column: x);
  for (var column = x - 1; column <= x + 1; column++) {
    if (column < 0 || column >= width) {
      continue;
    }
    final alpha = _alphaAt(bytes, width, column, y);
    if (alpha > best.alpha) {
      best = (alpha: alpha, column: column);
    }
  }
  return best;
}

(int, int, int) rgbAt(ByteData bytes, int width, int x, int y) {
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
List<int> paintedColumns(ByteData bytes, int width, int height) => [
  for (var x = 0; x < width; x++)
    if (_columnPainted(bytes, width, height, x)) x,
];
