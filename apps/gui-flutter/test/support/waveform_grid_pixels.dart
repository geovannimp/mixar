import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gui_flutter/core/utils/waveform_layout.dart';

/// The strip span shared by the waveform tests that read the grid pixels.
const gridStripSpanMs = 100000;

/// The grid picture is recorded two visible spans either side of the strip.
const gridWindowOriginMs = -2 * kWaveformVisibleMs;
const gridWindowSpanMs = gridStripSpanMs + 4 * kWaveformVisibleMs;

/// The height every grid picture is recorded at, before lane scaling.
const gridPictureHeight = 128;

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

/// The grid picture painter inside [within], if that lane is showing a grid.
Finder gridPaintFinder({Finder? within}) {
  final finder = find.byWidgetPredicate(
    (w) =>
        w is CustomPaint &&
        w.painter.runtimeType.toString() == '_BeatGridPicturePainter',
  );
  return within == null
      ? finder
      : find.descendant(of: within, matching: finder);
}

/// Source time → column in a recorded grid picture of [width].
int gridColumnFor(int sourceMs, int width) =>
    ((sourceMs - gridWindowOriginMs) / gridWindowSpanMs * width).round();

/// Rasterises the grid picture a lane is currently painting and reads its bar,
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
  final picture = (paint.painter as dynamic).picture as ui.Picture;
  final width = tester.getSize(finder).width.round();
  final bytes = await tester.runAsync(() async {
    final image = await picture.toImage(width, gridPictureHeight);
    final data = await image.toByteData();
    image.dispose();
    return data;
  });
  if (bytes == null) {
    return null;
  }
  final bar = _strongestColumn(
    bytes,
    width,
    x: gridColumnFor(barSourceMs, width),
  );
  final beat = _strongestColumn(
    bytes,
    width,
    x: gridColumnFor(beatSourceMs, width),
  );
  return GridSample(
    barAlpha: bar.alpha,
    beatAlpha: beat.alpha,
    barRgb: _rgbAt(bytes, width, bar.column),
    paintedColumns: _paintedColumns(bytes, width),
    width: width,
  );
}

int _alphaAt(ByteData bytes, int width, int x) =>
    bytes.getUint8(((gridPictureHeight ~/ 2) * width + x) * 4 + 3);

/// The strongest bar/beat alpha in a one-pixel neighbourhood and its column.
({int alpha, int column}) _strongestColumn(
  ByteData bytes,
  int width, {
  required int x,
}) {
  var best = (alpha: 0, column: x);
  for (var column = x - 1; column <= x + 1; column++) {
    final alpha = _alphaAt(bytes, width, column);
    if (alpha > best.alpha) {
      best = (alpha: alpha, column: column);
    }
  }
  return best;
}

(int, int, int) _rgbAt(ByteData bytes, int width, int x) {
  final i = ((gridPictureHeight ~/ 2) * width + x) * 4;
  return (bytes.getUint8(i), bytes.getUint8(i + 1), bytes.getUint8(i + 2));
}

bool _columnPainted(ByteData bytes, int width, int x) {
  for (var y = 0; y < gridPictureHeight; y++) {
    if (bytes.getUint8((y * width + x) * 4 + 3) > 0) {
      return true;
    }
  }
  return false;
}

List<int> _paintedColumns(ByteData bytes, int width) => [
  for (var x = 0; x < width; x++)
    if (_columnPainted(bytes, width, x)) x,
];
