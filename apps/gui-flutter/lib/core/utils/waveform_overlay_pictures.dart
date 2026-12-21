import 'dart:typed_data';
import 'dart:ui';

import 'package:gui_flutter/core/utils/waveform_beat_grid.dart';
import 'package:gui_flutter/core/utils/waveform_overlay_geometry.dart';

const _beatGridBar = Color.fromRGBO(150, 155, 165, 0.42);
const _beatGridBeat = Color.fromRGBO(150, 155, 165, 0.26);
// Grid editing keeps the same geometry but paints the active deck's marks in
// its accent, with the bars still clearly heavier than the beat ticks.
const _beatGridEditBarAlpha = 0.9;
const _beatGridEditBeatAlpha = 0.38;
// Phase arrows sit on top of the bar lines, so they get more weight than the
// grid itself without becoming chrome.
const _phaseArrow = Color.fromRGBO(190, 195, 205, 0.9);
const _pendingLoopIn = Color.fromRGBO(251, 191, 36, 0.95);

/// Paints beat lines and one phase arrow per bar directly onto [canvas].
///
/// Marks are batched into two point draws (one for bars, one for beats) and
/// the arrow triangles into one path, so a lane tick costs a handful of GPU
/// draw calls even for a dense grid. [xOffset] maps the viewport-local mark
/// coordinates onto the strip-wide layer; [size] is that layer's logical size.
void paintBeatGrid(
  Canvas canvas, {
  required List<BeatMark> marks,
  required Size size,
  List<double> phaseArrows = const [],
  Color? editAccent,
  double xOffset = 0,
}) {
  final accent = editAccent;
  final bar = Paint()
    ..color = accent == null
        ? _beatGridBar
        : accent.withValues(alpha: _beatGridEditBarAlpha)
    ..strokeWidth = 1
    ..isAntiAlias = false;
  final beat = Paint()
    ..color = accent == null
        ? _beatGridBeat
        : accent.withValues(alpha: _beatGridEditBeatAlpha)
    ..strokeWidth = 1
    ..isAntiAlias = false;
  final bars = <double>[];
  final beats = <double>[];
  final arrowBars = <double>[];
  for (final mark in marks) {
    // A 1-px vertical line centred on `rounded + 0.5` covers the same
    // physical pixel as the old [rounded, rounded + 1] filled rect.
    final x = (mark.x + xOffset).roundToDouble() + 0.5;
    if (mark.isBar) {
      bars.add(x);
    } else {
      beats.add(x);
    }
  }
  final arrows = Path();
  for (final phaseX in phaseArrows) {
    final arrowX = (phaseX + xOffset).roundToDouble();
    // The stored downbeat phase can differ from the even beat grid, so the
    // arrow carries its own bar line instead of trusting one to be there.
    arrowBars.add(arrowX + 0.5);
    // Top and bottom triangles converge on the bar point.
    arrows
      ..moveTo(arrowX - 5, 0)
      ..lineTo(arrowX + 5, 0)
      ..lineTo(arrowX, 8)
      ..close()
      ..moveTo(arrowX - 5, size.height)
      ..lineTo(arrowX + 5, size.height)
      ..lineTo(arrowX, size.height - 8)
      ..close();
  }
  if (bars.isNotEmpty) {
    canvas.drawRawPoints(
      PointMode.lines,
      _verticalLinePoints(bars, size.height),
      bar,
    );
  }
  if (beats.isNotEmpty) {
    canvas.drawRawPoints(
      PointMode.lines,
      _verticalLinePoints(beats, size.height),
      beat,
    );
  }
  if (arrowBars.isNotEmpty) {
    canvas
      ..drawRawPoints(
        PointMode.lines,
        _verticalLinePoints(arrowBars, size.height),
        bar,
      )
      ..drawPath(arrows, Paint()..color = _phaseArrow);
  }
}

Float32List _verticalLinePoints(List<double> xs, double height) {
  final points = Float32List(xs.length * 4);
  for (var i = 0; i < xs.length; i++) {
    final offset = i * 4;
    final x = xs[i];
    points[offset] = x;
    points[offset + 1] = 0;
    points[offset + 2] = x;
    points[offset + 3] = height;
  }
  return points;
}

/// Vertical amber marker for a pending Loop In (no active region yet).
Picture? recordPendingLoopInPicture({
  required int? pendingInMs,
  required int originMs,
  required int spanMs,
  required Size size,
}) {
  if (pendingInMs == null || spanMs <= 0) {
    return null;
  }
  final x = msToX(
    ms: pendingInMs,
    originMs: originMs,
    spanMs: spanMs,
    width: size.width,
  );
  final recorder = PictureRecorder();
  final canvas = Canvas(recorder, Offset.zero & size);
  final line = Paint()
    ..color = _pendingLoopIn
    ..strokeWidth = 2
    ..isAntiAlias = false;
  canvas.drawLine(Offset(x, 0), Offset(x, size.height), line);
  final flag = Paint()..color = _pendingLoopIn;
  canvas.drawPath(
    Path()
      ..moveTo(x, 0)
      ..lineTo(x + 8, 0)
      ..lineTo(x, 8)
      ..close(),
    flag,
  );
  return recorder.endRecording();
}
